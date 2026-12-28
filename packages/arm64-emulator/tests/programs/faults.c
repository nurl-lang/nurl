#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ucontext.h>
static sigjmp_buf j;
static void hs(int s, siginfo_t *i, void *u) {
  printf("%d %p\n", s, i->si_addr);
  siglongjmp(j, 1);
}
static void skip(int s, siginfo_t *i, void *u) {
  ((ucontext_t *)u)->uc_mcontext.pc += 4;
  ((ucontext_t *)u)->uc_mcontext.regs[0] = 77;
}
int main() {
  static char st[65536];
  stack_t k = {st, 0, sizeof st};
  sigaltstack(&k, 0);
  struct sigaction a;
  memset(&a, 0, sizeof a);
  a.sa_sigaction = hs;
  a.sa_flags = SA_SIGINFO | SA_ONSTACK;
  sigaction(SIGSEGV, &a, 0);
  for (int n = 0; n < 3; n++)
    if (!sigsetjmp(j, 1))
      *(volatile int *)0x7dead0000000 = 1;
  a.sa_sigaction = skip;
  sigaction(SIGILL, &a, 0);
  register long x asm("x0") = 5;
  asm volatile(".inst 0x00000000" : "+r"(x));
  printf("%ld\n", x);
  double d = 1.5;
  for (int i = 0; i < 3; i++) {
    d *= 1.5;
  }
  return 0;
}
