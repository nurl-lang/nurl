/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * tools/fuzz/faults.c - the kernel's rare answers, made common (AGORA-1555).
 * Preloaded into a program by tools/fuzz/faults.sh; Linux with glibc.
 *
 *   FAULT=short   a read or write of a file or a pipe moves only a part
 *   FAULT=eintr   a call that sleeps on a blocking socket, pipe or terminal,
 *                 a poll, a wait or a sleep is interrupted by a signal
 *   FAULT=slowfs  the same for a file: open, read, write, fsync, truncate,
 *                 lock (NFS, FUSE)
 *   FAULT_SEED    which calls; FAULT_ONE_IN how many (default 3)
 *   FAULT_LOG     a file that gets the number of faults given
 *
 * Only what POSIX or Linux allows, or a failure proves nothing:
 *   - a socket is never cut short: with EPOLLET a short read says that the
 *     socket is drained (epoll(7));
 *   - a write of up to PIPE_BUF bytes to a pipe is whole (pipe(7));
 *   - a non-blocking descriptor does not sleep, so it is not interrupted;
 *   - a file opened with O_DIRECT is left alone: its reads and writes are of
 *     whole blocks.
 * What libc calls for itself (fread, printf, getline) does not come here:
 * tools/tests/test_signals_io.py sends real signals for those. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/epoll.h>
#include <sys/file.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static int on, part, sleepy, slowfs, one_in = 3;
static atomic_uint state;
static atomic_long given;

__attribute__((constructor)) static void setup(void) {
    const char *m = getenv("FAULT"), *v;
    if (!m) return;
    part = !strcmp(m, "short");
    sleepy = !strcmp(m, "eintr");
    slowfs = !strcmp(m, "slowfs");
    if ((v = getenv("FAULT_SEED"))) state = (unsigned)atoi(v) * 2654435761u;
    if ((v = getenv("FAULT_ONE_IN")) && atoi(v) > 0) one_in = atoi(v);
    unsetenv("LD_PRELOAD"); /* this program, not those it starts */
    on = 1;
}

__attribute__((destructor)) static void report(void) {
    const char *p = getenv("FAULT_LOG");
    FILE *f = on && p ? fopen(p, "a") : NULL;
    if (f) { fprintf(f, "%ld\n", (long)given); fclose(f); }
}

static unsigned draw(void) {
    unsigned x = atomic_fetch_add(&state, 0x9e3779b9u);
    x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu;
    return x ^ (x >> 16);
}
static int now(int mode) {
    if (!on || !mode || draw() % (unsigned)one_in) return 0;
    given++;
    return 1;
}

enum { OTHER, FILE_, PIPE, SLEEPS }; /* SLEEPS: a socket or a terminal */
static int kind(int fd, int *blocks) {
    struct stat st;
    int e = errno, fl = fcntl(fd, F_GETFL), k = OTHER;
    if (fl >= 0 && !(fl & O_DIRECT) && fstat(fd, &st) == 0)
        k = S_ISREG(st.st_mode) ? FILE_ : S_ISFIFO(st.st_mode) ? PIPE
          : S_ISSOCK(st.st_mode) || S_ISCHR(st.st_mode) ? SLEEPS : OTHER;
    *blocks = !(fl & O_NONBLOCK);
    errno = e;
    return k;
}
static int interrupted(int fd) {
    int blocks, k;
    if (!on || !(sleepy || slowfs)) return 0;
    k = kind(fd, &blocks);
    if (k == FILE_ ? !now(slowfs) : k == OTHER || !blocks || !now(sleepy)) return 0;
    errno = EINTR;
    return 1;
}
static int asleep(void) { if (!now(sleepy)) return 0; errno = EINTR; return 1; }
static int on_slow_fs(void) { if (!now(slowfs)) return 0; errno = EINTR; return 1; }
static size_t a_part(int fd, size_t n, int writes) {
    int blocks, k;
    if (!on || !part || n < 2) return n;
    k = kind(fd, &blocks);
    if (k != FILE_ && (k != PIPE || (writes && n <= PIPE_BUF))) return n;
    return now(1) ? 1 + draw() % (n - 1) : n;
}

#define REAL(ret, name, ...) \
    static ret (*real)(__VA_ARGS__); \
    if (!real) *(void **)&real = dlsym(RTLD_NEXT, name)

ssize_t read(int fd, void *b, size_t n) {
    REAL(ssize_t, "read", int, void *, size_t);
    return interrupted(fd) ? -1 : real(fd, b, a_part(fd, n, 0));
}
ssize_t write(int fd, const void *b, size_t n) {
    REAL(ssize_t, "write", int, const void *, size_t);
    return interrupted(fd) ? -1 : real(fd, b, a_part(fd, n, 1));
}
ssize_t readv(int fd, const struct iovec *v, int n) {
    REAL(ssize_t, "readv", int, const struct iovec *, int);
    return interrupted(fd) ? -1 : real(fd, v, n);
}
ssize_t writev(int fd, const struct iovec *v, int n) {
    REAL(ssize_t, "writev", int, const struct iovec *, int);
    if (interrupted(fd)) return -1;
    size_t all = 0;
    for (int k = 0; k < n; k++) all += v[k].iov_len;
    size_t some = a_part(fd, all, 1);
    if (some < all) {   /* of the first vector that has bytes */
        while (v->iov_len == 0) v++;
        struct iovec w = { v->iov_base, v->iov_len < some ? v->iov_len : some };
        return real(fd, &w, 1);
    }
    return real(fd, v, n);
}
#define AT(name, buf, w) \
    ssize_t name(int fd, buf b, size_t n, off_t at) { \
        REAL(ssize_t, #name, int, buf, size_t, off_t); \
        return interrupted(fd) ? -1 : real(fd, b, a_part(fd, n, w), at); \
    }
AT(pread, void *, 0) AT(pread64, void *, 0)
AT(pwrite, const void *, 1) AT(pwrite64, const void *, 1)

ssize_t recv(int fd, void *b, size_t n, int f) {
    REAL(ssize_t, "recv", int, void *, size_t, int);
    return interrupted(fd) ? -1 : real(fd, b, n, f);
}
ssize_t send(int fd, const void *b, size_t n, int f) {
    REAL(ssize_t, "send", int, const void *, size_t, int);
    return interrupted(fd) ? -1 : real(fd, b, n, f);
}
ssize_t recvfrom(int fd, void *b, size_t n, int f, struct sockaddr *a, socklen_t *l) {
    REAL(ssize_t, "recvfrom", int, void *, size_t, int, struct sockaddr *, socklen_t *);
    return interrupted(fd) ? -1 : real(fd, b, n, f, a, l);
}
ssize_t sendto(int fd, const void *b, size_t n, int f, const struct sockaddr *a, socklen_t l) {
    REAL(ssize_t, "sendto", int, const void *, size_t, int, const struct sockaddr *, socklen_t);
    return interrupted(fd) ? -1 : real(fd, b, n, f, a, l);
}
ssize_t recvmsg(int fd, struct msghdr *m, int f) {
    REAL(ssize_t, "recvmsg", int, struct msghdr *, int);
    return interrupted(fd) ? -1 : real(fd, m, f);
}
ssize_t sendmsg(int fd, const struct msghdr *m, int f) {
    REAL(ssize_t, "sendmsg", int, const struct msghdr *, int);
    return interrupted(fd) ? -1 : real(fd, m, f);
}
int accept(int fd, struct sockaddr *a, socklen_t *l) {
    REAL(int, "accept", int, struct sockaddr *, socklen_t *);
    return interrupted(fd) ? -1 : real(fd, a, l);
}
int accept4(int fd, struct sockaddr *a, socklen_t *l, int f) {
    REAL(int, "accept4", int, struct sockaddr *, socklen_t *, int);
    return interrupted(fd) ? -1 : real(fd, a, l, f);
}

int poll(struct pollfd *p, nfds_t n, int ms) {
    REAL(int, "poll", struct pollfd *, nfds_t, int);
    return ms && asleep() ? -1 : real(p, n, ms);
}
int epoll_wait(int e, struct epoll_event *v, int n, int ms) {
    REAL(int, "epoll_wait", int, struct epoll_event *, int, int);
    return ms && asleep() ? -1 : real(e, v, n, ms);
}
pid_t waitpid(pid_t p, int *st, int f) {
    REAL(pid_t, "waitpid", pid_t, int *, int);
    return !(f & WNOHANG) && asleep() ? -1 : real(p, st, f);
}
int nanosleep(const struct timespec *t, struct timespec *left) {
    REAL(int, "nanosleep", const struct timespec *, struct timespec *);
    if (!asleep()) return real(t, left);
    if (left) *left = *t;
    return -1;
}
int clock_nanosleep(clockid_t c, int f, const struct timespec *t, struct timespec *left) {
    REAL(int, "clock_nanosleep", clockid_t, int, const struct timespec *, struct timespec *);
    if (!now(sleepy)) return real(c, f, t, left);
    if (left && !f) *left = *t;
    return EINTR;
}

#define OPEN(name) \
    int name(const char *p, int f, ...) { \
        REAL(int, #name, const char *, int, ...); \
        va_list a; va_start(a, f); \
        /* (O_TMPFILE has O_DIRECTORY's bit in it) */ \
        int m = (f & O_CREAT) || (f & O_TMPFILE) == O_TMPFILE ? va_arg(a, int) : 0; \
        va_end(a); \
        return on_slow_fs() ? -1 : real(p, f, m); \
    }
OPEN(open) OPEN(open64)
int fsync(int fd) { REAL(int, "fsync", int); return on_slow_fs() ? -1 : real(fd); }
int fdatasync(int fd) { REAL(int, "fdatasync", int); return on_slow_fs() ? -1 : real(fd); }
int flock(int fd, int op) { REAL(int, "flock", int, int); return on_slow_fs() ? -1 : real(fd, op); }
int truncate(const char *p, off_t n) { REAL(int, "truncate", const char *, off_t); return on_slow_fs() ? -1 : real(p, n); }
int ftruncate(int fd, off_t n) { REAL(int, "ftruncate", int, off_t); return on_slow_fs() ? -1 : real(fd, n); }
