#include <poll.h>
#include <stdio.h>
#include <sys/select.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>
int main() {
  struct timespec a, b;
  clock_gettime(CLOCK_MONOTONIC, &a);
  usleep(20000);
  struct timespec d = {0, 10000000};
  nanosleep(&d, 0);
  poll(0, 0, 10);
  struct timeval t = {0, 10000};
  select(0, 0, 0, 0, &t);
  clock_gettime(CLOCK_MONOTONIC, &b);
  double e = (b.tv_sec - a.tv_sec) + (b.tv_nsec - a.tv_nsec) / 1e9;
  printf("%d\n", e >= 0.05 && e < 2);
  printf("%d\n", time(0) > 1700000000);
  struct tm *g = gmtime(&(time_t){86400});
  printf("%d\n", g->tm_mday);
  printf("%ld\n", sysconf(_SC_PAGESIZE));
}
