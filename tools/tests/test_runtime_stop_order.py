#!/usr/bin/env python3
"""The orders a stop of the fiber runtime can take against another thread, one
after the other (AGORA-1515). Threads meet in them once in many thousand
rounds (compiler/tests/runtime_stop_against_spawns.nu); here the runtime's own
steps are called in the losing order, so a runtime that loses them hangs."""
import os
from pathlib import Path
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

with tempfile.TemporaryDirectory(prefix='stoporder.') as tmp:
    src, exe = Path(tmp, 'probe.c'), Path(tmp, 'probe')
    src.write_text(PROBE)
    for flags in (['-O2'], ['-O1', '-g', '-fsanitize=address,undefined', '-fno-sanitize-recover=all']):
        built = subprocess.run([os.environ.get('CC', 'clang'), *flags, '-w', '-I', str(ROOT), str(src), '-o', str(exe),
                                '-lm', '-lpthread', '-ldl'], capture_output=True, text=True)
        if built.returncode:
            sys.exit('test_runtime_stop_order: does not build:\n' + built.stderr[-3000:])
        env = dict(os.environ, LSAN_OPTIONS='use_stacks=0:use_registers=0')
        for _ in range(3):
            run = subprocess.run([str(exe)], capture_output=True, text=True, timeout=60, env=env)
            if run.returncode or run.stdout != 'ok\n':
                sys.exit('test_runtime_stop_order: %s: exit %d (-14: it hung)\n%s' % (' '.join(flags), run.returncode, run.stderr[-3000:]))
print('test_runtime_stop_order: ok')
