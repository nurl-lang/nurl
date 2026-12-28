#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
int main() {
  long s = 0;
  for (int i = 0; i < 300; i++) {
    char *p = malloc(4 << 20);
    memset(p, i, 4 << 20);
    s += p[12345];
    free(p);
  }
  for (int i = 0; i < 200; i++) {
    char *p = mmap(0, 1 << 20, 3, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) {
      puts("mmap failed");
      return 1;
    }
    s += p[77];
    p[77] = 1;
    munmap(p, 1 << 20);
  }
  char *q = malloc(10);
  for (int i = 10; i < 20000000; i *= 2)
    q = realloc(q, i), q[i - 1] = 1;
  printf("%ld\n", s);
}
