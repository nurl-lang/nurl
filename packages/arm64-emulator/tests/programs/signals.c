#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
static volatile int got;
static sigjmp_buf j;
static void h(int s) { got += s; }
static void hs(int s, siginfo_t *i, void *u) { siglongjmp(j, 1); }
int main() {
  signal(SIGUSR1, h);
  raise(SIGUSR1);
  printf("got %d\n", got);
  kill(getpid(), SIGUSR1);
  printf("got %d\n", got);
  struct sigaction a;
  memset(&a, 0, sizeof a);
  a.sa_sigaction = hs;
  a.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &a, 0);
  if (!sigsetjmp(j, 1)) {
    *(volatile int *)0xdeadbeef000 = 1;
    puts("no");
  } else
    puts("caught");
  signal(SIGALRM, h);
  // blocked until the wait has begun
  sigset_t block, old;
  sigemptyset(&block);
  sigaddset(&block, SIGALRM);
  sigprocmask(SIG_BLOCK, &block, &old);
  alarm(1);
  sigsuspend(&old);
  sigprocmask(SIG_SETMASK, &old, 0);
  printf("got %d\n", got);
  fflush(stdout);
  raise(SIGTERM);
  return 3;
}
