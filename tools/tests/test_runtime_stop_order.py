#!/usr/bin/env python3
"""The orders a stop of the fiber runtime can take against another thread, one
after the other (AGORA-1515). Threads meet in them once in many thousand
rounds (compiler/tests/runtime_stop_against_spawns.nu); here the runtime's own
steps are called in the losing order, so a runtime that loses them hangs."""
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PROBE = r'''
#include "stdlib/runtime.c"
#include <assert.h>
static int ran;
static void body(void *env) { (void)env; __atomic_add_fetch(&ran, 1, __ATOMIC_SEQ_CST); }
static NurlFiber *made(void) {
    nurl__sched_ensure();
    NurlFiber *f = nurl__fiber_alloc((void *)body, NULL, 1);
    assert(f);
    return f;
}
static void stopper(void *env) { (void)env; nurl_runtime_shutdown(); }
int main(void) {
    alarm(20);
    /* The runtime is on when the thread looks, and stopped before it queues
     * the fiber: the fiber runs, and its join returns. */
    NurlFiber *f = made();
    nurl_runtime_shutdown();
    nurl__enqueue_new(f);
    nurl_fiber_join((long long)(uintptr_t)f);
    assert(ran == 1);

    /* The same when a fiber asks for the stop, which nobody has finished. */
    f = made();
    nurl_fiber_spawn((void *)stopper, NULL);
    while (!NURL_SCHED_STOPPING()) sched_yield();
    nurl__enqueue_new(f);
    nurl_fiber_join((long long)(uintptr_t)f);
    assert(ran == 2);

    /* Queued first and stopped then: abandoned if no worker was faster, and
     * the join returns either way. */
    for (int i = 0; i < 50; i++) {
        f = made();
        nurl__enqueue_new(f);
        nurl_runtime_shutdown();
        nurl_fiber_join((long long)(uintptr_t)f);
    }
    assert(ran >= 2 && ran <= 52);

    /* The runtime counts right after all that: runtime_run waits for these. */
    int before = ran;
    for (int i = 0; i < 100; i++) nurl_fiber_spawn((void *)body, NULL);
    nurl_runtime_run();
    assert(ran == before + 100);
    nurl_runtime_shutdown();
    puts("ok");
    return 0;
}
'''

# (AGORA-2145) A fiber that one worker's thread leaves and another's takes up:
# with ASan it writes the bounds of the stack it came from into that thread's
# own memory. The first thread is there all the while, so the write is seen by
# where it is missing, and not by a fault that comes when that memory is gone.
MOVED = r'''
#include "stdlib/runtime.c"
#include <assert.h>
#ifdef NURL_FIBER_ASAN
static NurlWorker w[2];
static NurlFiber *f;
static pthread_barrier_t left, taken;
static void body(void *env) { (void)env; nurl_fiber_yield(); nurl_fiber_yield(); }
static void *run_on(void *arg) {
    int k = (int)(intptr_t)arg;
    char here;
    if (k == 1) pthread_barrier_wait(&left);
    nurl__tls_worker = &w[k];
    w[k].current = f;
    nurl__swap_to_fiber(&w[k], f);
    uintptr_t lo = (uintptr_t)nurl__tls_loop_lo, at = (uintptr_t)&here;
    assert(lo && at >= lo && at < lo + nurl__tls_loop_size);
    if (k == 0) pthread_barrier_wait(&left);
    pthread_barrier_wait(&taken);
    if (k == 1) {
        nurl__swap_to_fiber(&w[k], f);
        assert(f->state == NF_DONE);
    }
    nurl__tls_worker = NULL;
    return NULL;
}
int main(void) {
    alarm(20);
    f = nurl__fiber_alloc((void *)body, NULL, 1);
    assert(f);
    pthread_barrier_init(&left, NULL, 2);
    pthread_barrier_init(&taken, NULL, 2);
    pthread_t t[2];
    for (int k = 0; k < 2; k++) assert(!pthread_create(&t[k], NULL, run_on, (void *)(intptr_t)k));
    for (int k = 0; k < 2; k++) pthread_join(t[k], NULL);
    puts("ok");
    return 0;
}
#else
int main(void) { puts("ok"); return 0; }
#endif
'''

# The process ends while fibers have not. What a waiting one's frame holds is
# held; what one that has ended let go of is lost, and LeakSanitizer says so.
ALIVE = r'''
#include "stdlib/runtime.c"
#include <assert.h>
static int up;
static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
__attribute__((noinline)) static void use(void *p) { __asm__ volatile("" : : "r"(p) : "memory"); }
static void waits(void *env) {
    (void)env;
    char *held = malloc(1111);
    use(held);
    pthread_mutex_lock(&m);
    __atomic_add_fetch(&up, 1, __ATOMIC_SEQ_CST);
    nurl_fiber_park_with_mutex((long long)(uintptr_t)&m);
    use(held);
    free(held);
}
static void loses(void *env) {
    (void)env;
    use(malloc(777));
    __atomic_add_fetch(&up, 1, __ATOMIC_SEQ_CST);
}
int main(int argc, char **argv) {
    (void)argv;
    alarm(20);
    nurl_runtime_init(1);
    for (int k = 0; k < 3; k++) nurl_fiber_spawn((void *)waits, NULL);
    if (argc > 1) nurl_fiber_spawn((void *)loses, NULL);
    while (__atomic_load_n(&up, __ATOMIC_SEQ_CST) < 3 + (argc > 1)) sched_yield();
    usleep(50000);   /* the last one's switch away */
    puts("ok");
    fflush(stdout);  /* (LeakSanitizer ends the process its own way) */
    nurl_exit(0);
}
'''


def lost(exe, env, *args):
    """The sizes of the blocks LeakSanitizer calls lost."""
    run = subprocess.run([str(exe), *args], capture_output=True, text=True, timeout=60, env=env)
    if run.stdout != 'ok\n':
        sys.exit('test_runtime_stop_order: ALIVE: exit %d\n%s' % (run.returncode, run.stderr[-3000:]))
    return sorted(set(re.findall(r'leak of (\d+) byte', run.stderr)))


with tempfile.TemporaryDirectory(prefix='stoporder.') as tmp:
    src, exe = Path(tmp, 'probe.c'), Path(tmp, 'probe')
    ASAN = ['-g', '-fsanitize=address,undefined', '-fno-sanitize-recover=all']
    for probe, flags in ((PROBE, ['-O2']), (PROBE, ['-O1', *ASAN]), (MOVED, ['-O2', *ASAN]), (ALIVE, ['-O2', *ASAN])):
        src.write_text(probe)
        built = subprocess.run([os.environ.get('CC', 'clang'), *flags, '-w', '-I', str(ROOT), str(src), '-o', str(exe),
                                '-lm', '-lpthread', '-ldl'], capture_output=True, text=True)
        if built.returncode:
            sys.exit('test_runtime_stop_order: does not build:\n' + built.stderr[-3000:])
        env = dict(os.environ, LSAN_OPTIONS='use_stacks=0:use_registers=0')
        if probe is ALIVE and (lost(exe, env), lost(exe, env, 'lose')) != ([], ['777']):
            sys.exit('test_runtime_stop_order: lost at the end: %s, and with a fiber that loses 777 bytes: %s'
                     % (lost(exe, env), lost(exe, env, 'lose')))
        for _ in range(3):
            run = subprocess.run([str(exe)], capture_output=True, text=True, timeout=60, env=env)
            if run.returncode or run.stdout != 'ok\n':
                sys.exit('test_runtime_stop_order: %s: exit %d (-14: it hung)\n%s' % (' '.join(flags), run.returncode, run.stderr[-3000:]))
print('test_runtime_stop_order: ok')
