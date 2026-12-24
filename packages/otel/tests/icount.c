/*
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * icount.c — how many instructions a program executes, and how often it
 * asks libc for memory. For gates on cost: neither number moves with the
 * machine's load, as time does, and counting them needs nothing but Linux.
 *
 *   cc -O2 -o icount icount.c
 *   cc -O2 -shared -fPIC -DICOUNT_MALLOC -o icount_malloc.so icount.c
 *
 *   ./icount PROGRAM [ARG...]                          "icount: N instructions"
 *   LD_PRELOAD=./icount_malloc.so PROGRAM [ARG...]     "icount: N allocations"
 *
 * on standard error, after the program's own. Instructions are counted from
 * the program's first write to standard error on, one at a time: some tens of
 * thousands a second, so let it say it is ready, measure two short runs and
 * subtract. Of a program with threads only the first is counted.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#ifdef ICOUNT_MALLOC

extern void *__libc_malloc(size_t), *__libc_calloc(size_t, size_t), *__libc_realloc(void *, size_t);
static long long count;
void *malloc(size_t n)            { __atomic_fetch_add(&count, 1, __ATOMIC_RELAXED); return __libc_malloc(n); }
void *calloc(size_t n, size_t m)  { __atomic_fetch_add(&count, 1, __ATOMIC_RELAXED); return __libc_calloc(n, m); }
void *realloc(void *p, size_t n)  { __atomic_fetch_add(&count, 1, __ATOMIC_RELAXED); return __libc_realloc(p, n); }
__attribute__((destructor)) static void told(void) {
    char line[64];
    int n = snprintf(line, sizeof line, "icount: %lld allocations\n", __atomic_load_n(&count, __ATOMIC_RELAXED));
    ssize_t r = write(2, line, (size_t)n);
    (void)r;
}

#else

#include <signal.h>
#include <sys/ptrace.h>
#include <sys/syscall.h>
#include <sys/wait.h>

static void fail(const char *what) { fprintf(stderr, "icount: %s failed (errno %d)\n", what, errno); exit(2); }

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: icount PROGRAM [ARG...]\n"); return 2; }
    pid_t child = fork();
    if (child < 0) fail("fork");
    if (child == 0) {
        if (ptrace(PTRACE_TRACEME, 0, 0, 0) != 0) fail("ptrace");
        execvp(argv[1], argv + 1);
        fail(argv[1]);
    }
    int status, ready = 0;
    long long steps = 0;
    if (waitpid(child, &status, 0) != child) fail("waitpid");   /* the exec */
    if (ptrace(PTRACE_SETOPTIONS, child, 0, (long)PTRACE_O_TRACESYSGOOD) != 0) fail("ptrace");
    while (WIFSTOPPED(status)) {
        /* A stop of the tracer's making is not the program's; a signal is. */
        int sig = WSTOPSIG(status);
        if (sig == (SIGTRAP | 0x80)) {
            struct __ptrace_syscall_info call;
            if (ptrace(PTRACE_GET_SYSCALL_INFO, child, (void *)sizeof call, &call) < 0) fail("ptrace");
            if (call.op == PTRACE_SYSCALL_INFO_ENTRY && call.entry.nr == SYS_write && call.entry.args[0] == 2) ready = 1;
        }
        if (sig == SIGTRAP || sig == (SIGTRAP | 0x80)) sig = 0;
        if (ptrace(ready ? PTRACE_SINGLESTEP : PTRACE_SYSCALL, child, 0, (long)sig) != 0) fail("ptrace");
        steps += ready;
        if (waitpid(child, &status, 0) != child) fail("waitpid");
    }
    fprintf(stderr, "icount: %lld instructions\n", steps);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

#endif
