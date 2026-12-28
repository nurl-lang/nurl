// A file written through a shared mapping, and memory that is given back.
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
int main(int n_args, char **args) {
  // where both runs may write
  if (n_args > 1 && chdir(args[1])) return 99;
  int fd = open("m", O_RDWR | O_CREAT | O_TRUNC, 0644);
  ftruncate(fd, 9000);
  char *p = mmap(0, 9000, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
  strcpy(p + 5000, "through the mapping");
  char b[32] = {0};
  pread(fd, b, 31, 5000);
  puts(b);
  close(fd);
  strcpy(p, "after close");
  munmap(p, 9000);
  fd = open("m", O_RDONLY);
  char *q = mmap(0, 9000, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);
  puts(q);
  strcpy(q, "private");
  memset(b, 0, 32);
  read(fd, b, 11);
  puts(b);
  rename("m", "n");
  struct stat s;
  int m = stat("m", &s), n2 = stat("n", &s);
  printf("%d %d %ld\n", m, n2, n2 ? -1 : (long)s.st_size);
  unlink("n");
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
