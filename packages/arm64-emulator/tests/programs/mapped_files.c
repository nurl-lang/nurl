// A file written through a shared mapping, and memory that is given back.
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
int main(void) {
  int fd = open("/tmp/m", O_RDWR | O_CREAT | O_TRUNC, 0644);
  ftruncate(fd, 9000);
  char *p = mmap(0, 9000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  strcpy(p + 5000, "through the mapping");
  char b[32] = {0};
  pread(fd, b, 31, 5000);
  puts(b);
  close(fd);
  strcpy(p, "after close");
  munmap(p, 9000);
  fd = open("/tmp/m", O_RDONLY);
  char *q = mmap(0, 9000, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
  puts(q);
  strcpy(q, "private");
  memset(b, 0, 32);
  read(fd, b, 11);
  puts(b);
  rename("/tmp/m", "/tmp/n");
  struct stat s;
  printf("%d %d %ld\n", stat("/tmp/m", &s), stat("/tmp/n", &s), (long)s.st_size);
  unlink("/tmp/n");
  long sum = 0;
  for (int i = 0; i < 2000; i++) {
    size_t n = (1 + i % 7) << 20;
    char *r = mmap(0, n, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (r == MAP_FAILED) return puts("no room"), 1;
    sum += r[0] + r[n - 1];
    r[0] = r[n - 1] = 1;
    munmap(r, n / 2 & ~4095);
    munmap(r + (n / 2 & ~4095), n - (n / 2 & ~4095));
  }
  printf("%ld\n", sum);
}
