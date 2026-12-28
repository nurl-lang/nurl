#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(int n_args, char **args) {
  // where both runs may write
  if (n_args > 1 && chdir(args[1])) return 99;
  int a = open("a", O_RDWR | O_CREAT | O_TRUNC, 0644),
      b = open("b", O_RDWR | O_CREAT | O_TRUNC, 0644);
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
  int d = open("a", O_RDONLY);
  char y[40] = {0};
  write(a, "!", 1);
  read(d, y, 39);
  printf("%s\n", y);
  unlink("a");
  unlink("b");
}
