// Mapped files that overlap, shrink and are written behind their back; and
// what a handler sees of an instruction that could not reach its memory.
#include <fcntl.h>
#include <poll.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/sendfile.h>
#include <sys/wait.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>
#define P 4096
static sigjmp_buf back;
static volatile unsigned long base, target;
static volatile int usr;
static void fault(int s, siginfo_t *i, void *u) {
  ucontext_t *c = u;
  base = c->uc_mcontext.regs[9];
  target = c->uc_mcontext.regs[10];
  siglongjmp(back, 1);
}
static int blocked_inside = -1;
static void on_usr(int s) {
  sigset_t now;
  sigprocmask(SIG_BLOCK, 0, &now);
  blocked_inside = sigismember(&now, SIGUSR2);
  usr++;
}
static void show(int fd, int n) {
  char b[3] = {0};
  for (int k = 0; k < n; k++) {
    pread(fd, b, 2, k * P);
    printf("%s ", b[0] ? b : "--");
  }
  puts("");
}
int main(int n, char **v) {
  if (n > 1 && chdir(v[1])) return 99;
  int fd = open("m", O_RDWR | O_CREAT | O_TRUNC, 0644);
  ftruncate(fd, 4 * P);
  char *a = mmap(0, 4 * P, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  char *b = mmap(0, 4 * P, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  // two views, and a write to the file itself
  memcpy(a, "a0", 2);
  msync(a, P, MS_SYNC);
  memcpy(b + P, "b1", 2);
  msync(b, 2 * P, MS_SYNC);
  pwrite(fd, "f2", 2, 2 * P);
  show(fd, 4);
  printf("%.2s %.2s %.2s %.2s\n", b, a + P, a + 2 * P, b + 2 * P);
  munmap(b, 4 * P);
  // the first page goes, the others stay with the file
  munmap(a, P);
  memcpy(a + 3 * P, "a3", 2);
  // a page of its own in the middle: not the file's any more
  char *own = mmap(a + 2 * P, P, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
  memcpy(own, "XX", 2);
  memcpy(a + P, "a1", 2);
  msync(a + P, P, MS_SYNC);
  msync(a + 3 * P, P, MS_SYNC);
  show(fd, 4);
  // a child writes through what it inherited
  if (!fork()) {
    memcpy(a + P, "c1", 2);
    msync(a + P, P, MS_SYNC);
    _exit(0);
  }
  wait(0);
  show(fd, 4);
  close(fd);
  // the tail of the last page: written after the file has grown over it
  fd = open("t", O_RDWR | O_CREAT | O_TRUNC, 0644);
  write(fd, "A", 1);
  char *t = mmap(0, P, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  ftruncate(fd, 2);
  t[1] = 'B';
  printf("sync %d ", fsync(fd));
  show(fd, 1);
  // one byte unmapped is a page unmapped, and what comes there is not the file's
  munmap(t, 1);
  t = mmap(t, P, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
  memset(t, 'Z', P);
  fsync(fd);
  show(fd, 1);
  munmap(t, P);
  // a short mapping has a whole clean page
  t = mmap(0, 1, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  printf("tail %d\n", t[P - 1]);
  close(fd);
  fd = open("t", O_RDONLY);
  printf("read-only %d\n", mmap(0, P, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0) == MAP_FAILED);
  close(fd);
  // a view for reading only sees what another writes
  fd = open("t", O_RDWR);
  t = mmap(0, P, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  char *view = mmap(0, P, PROT_READ, MAP_SHARED, fd, 0);
  t[0] = 'Q';
  msync(t, P, MS_SYNC);
  printf("view %c\n", view[0]);
  int only = open("t", O_RDONLY);
  char *locked = mmap(0, P, PROT_READ, MAP_SHARED, only, 0);
  printf("unprotect %d %d\n", mprotect(view, P, PROT_READ | PROT_WRITE), mprotect(locked, P, PROT_READ | PROT_WRITE));
  // sendfile sends what the mapping holds
  t[1] = '!';
  off_t from = 0;
  fflush(stdout);
  sendfile(1, fd, &from, 2);
  puts("");
  close(only);
  close(fd);
  // a fixed mapping is not handed out again
  char *low = mmap(0, P, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  char *fixed = mmap(low - 8 * P, P, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
  strcpy(fixed, "mine");
  for (int k = 0; k < 40; k++) {
    char *q = mmap(0, P, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memset(q, 1, P);
  }
  puts(fixed);
  // a fault leaves the registers as they were
  struct sigaction s = {0};
  s.sa_sigaction = fault;
  s.sa_flags = SA_SIGINFO;
  sigaction(SIGSEGV, &s, 0);
  if (!sigsetjmp(back, 1))
    __asm__ volatile("mov x9, %0\n mov x10, #77\n ldr x10, [x9, #8]!" : : "r"(0xdeadbeef000) : "x9", "x10", "memory");
  printf("%lx %lu\n", base, target);
  // a call through the link register
  long r;
  __asm__ volatile("adr x30, 1f\n blr x30\n mov %0, #1\n b 2f\n 1: mov %0, #2\n 2:" : "=r"(r) : : "x30");
  printf("%ld\n", r);
  // a mask for the time of the wait only
  signal(SIGUSR1, on_usr);
  sigset_t block, none, now;
  sigemptyset(&none);
  sigemptyset(&block);
  sigaddset(&block, SIGUSR1);
  sigaddset(&block, SIGUSR2);
  sigprocmask(SIG_BLOCK, &block, 0);
  raise(SIGUSR1);
  printf("%d ", usr);
  r = ppoll(0, 0, 0, &none);
  sigprocmask(SIG_BLOCK, 0, &now);
  printf("%ld %d %d %d\n", r, usr, sigismember(&now, SIGUSR1), blocked_inside);
  // an alarm ends a sleep
  signal(SIGALRM, on_usr);
  // again and again: the first may come before the sleep has begun
  ualarm(50000, 50000);
  struct timespec long_time = {20, 0}, left;
  r = nanosleep(&long_time, &left);
  ualarm(0, 0);
  printf("%ld %d\n", r, r == -1 && left.tv_sec >= 15);
}
