#include <errno.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
static volatile int n;
static void h(int s) { n++; }
int main() {
  printf("sys %d\n", WEXITSTATUS(0x300));
  fflush(stdout);
  pid_t p = fork();
  if (!p) {
    pause();
    _exit(1);
  }
  usleep(20000);
  kill(p, SIGTERM);
  int st;
  waitpid(p, &st, 0);
  printf("sig %d %d\n", WIFSIGNALED(st), WTERMSIG(st));
  signal(SIGCHLD, h);
  p = fork();
  if (!p)
    _exit(0);
  while (!n)
    usleep(1000);
  printf("chld %d\n", n);
  wait(0);
  int f[2];
  pipe(f);
  signal(SIGPIPE, SIG_IGN);
  close(f[0]);
  int r = write(f[1], "x", 1);
  printf("epipe %d %s\n", r, strerror(errno));
  struct sigaction a = {0};
  a.sa_handler = h;
  sigaction(SIGALRM, &a, 0);
  r = read(0, &r, 0);
  int g[2];
  pipe(g);
  char c;
  // again and again: the first may come before the read has begun
  ualarm(20000, 20000);
  r = read(g[0], &c, 1);
  int e = errno;
  ualarm(0, 0);
  printf("eintr %d %d\n", r, e == EINTR);
  if (!(p = fork())) {
    abort();
  }
  waitpid(p, &st, 0);
  printf("abrt %d\n", WTERMSIG(st));
  return 0;
}
