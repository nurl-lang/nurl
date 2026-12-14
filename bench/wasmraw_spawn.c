// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
//
// bench/wasmraw_spawn.c — runs one benchmark process for bench/wasmraw.py
// and reports what it cost.
//
//   wasmraw_spawn TIMEOUT_S STDOUT_FILE|- -- PROGRAM [ARG]...
//
// The child's stdin and stderr are /dev/null; its stdout goes to STDOUT_FILE,
// or to /dev/null for `-`. The environment and working directory are this
// process's. Prints one line to its own stdout:
//
//   <status> <exit> <wall_ns> <user_us> <sys_us> <maxrss_kib>
//
// status: ok (exit 0), fail (any other exit or a signal), timeout (ended by
// the SIGKILL sent after TIMEOUT_S seconds). wall_ns: CLOCK_MONOTONIC read
// immediately before fork(2) and immediately after wait4(2) returns. user_us, sys_us,
// maxrss_kib: the child's rusage from that wait4(2).
//
// It exists because a child forked from the Python harness itself inherits
// the harness's resident set as its peak-RSS high-water mark across exec;
// forked from this small process, the inherited part is this process's.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t timed_out = 0;
static volatile pid_t child = 0;

static void on_alarm(int sig) {
  (void)sig;
  timed_out = 1;
  if (child > 0) kill(child, SIGKILL);
}

int main(int argc, char **argv) {
  if (argc < 5 || strcmp(argv[3], "--") != 0) {
    fprintf(stderr, "usage: wasmraw_spawn TIMEOUT_S STDOUT_FILE|- -- PROGRAM [ARG]...\n");
    return 2;
  }
  unsigned timeout_s = (unsigned)strtoul(argv[1], NULL, 10);
  const char *outpath = argv[2];

  int devnull = open("/dev/null", O_RDWR);
  int outfd = strcmp(outpath, "-") == 0 ? devnull
                                        : open(outpath, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  if (devnull < 0 || outfd < 0) {
    perror("wasmraw_spawn: open");
    return 2;
  }

  struct sigaction sa;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_alarm;
  sigaction(SIGALRM, &sa, NULL);

  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  pid_t pid = fork();
  if (pid < 0) {
    perror("wasmraw_spawn: fork");
    return 2;
  }
  if (pid == 0) {
    dup2(devnull, 0);
    dup2(outfd, 1);
    dup2(devnull, 2);
    execvp(argv[4], &argv[4]);
    _exit(127);
  }
  child = pid;
  if (timeout_s > 0) alarm(timeout_s);

  int status = 0;
  struct rusage ru;
  for (;;) {
    pid_t r = wait4(pid, &status, 0, &ru);
    if (r == pid) break;
    if (r < 0 && errno == EINTR) continue;
    perror("wasmraw_spawn: wait4");
    return 2;
  }
  clock_gettime(CLOCK_MONOTONIC, &t1);
  alarm(0);
  child = 0;

  long long wall_ns = (long long)(t1.tv_sec - t0.tv_sec) * 1000000000LL + (t1.tv_nsec - t0.tv_nsec);
  long long user_us = (long long)ru.ru_utime.tv_sec * 1000000LL + ru.ru_utime.tv_usec;
  long long sys_us = (long long)ru.ru_stime.tv_sec * 1000000LL + ru.ru_stime.tv_usec;
  int code = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
  // A timeout is the deadline's SIGKILL ending the child. An alarm that
  // fires after the child has already exited on its own changes nothing.
  int killed_by_deadline = timed_out && WIFSIGNALED(status) && WTERMSIG(status) == SIGKILL;
  const char *st = killed_by_deadline ? "timeout"
                                      : (WIFEXITED(status) && code == 0 ? "ok" : "fail");
  printf("%s %d %lld %lld %lld %ld\n", st, code, wall_ns, user_us, sys_us, ru.ru_maxrss);
  return 0;
}
