#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main() {
  int a = open("/tmp/a", O_RDWR | O_CREAT | O_TRUNC, 0644),
      b = open("/tmp/b", O_RDWR | O_CREAT | O_TRUNC, 0644);
  write(b, "BBBBBBBB", 8);
  for (int i = 0; i < 4; i++)
    write(a, "aaaa", 4);
  lseek(b, 0, 0);
  char x[9] = {0};
  read(b, x, 8);
  printf("%s\n", x);
  int c = dup(a);
  write(c, "zz", 2);
  printf("%ld\n", (long)lseek(a, 0, 1));
  int d = open("/tmp/a", O_RDONLY);
  char y[40] = {0};
  write(a, "!", 1);
  read(d, y, 39);
  printf("%s\n", y);
  unlink("/tmp/a");
  unlink("/tmp/b");
}
