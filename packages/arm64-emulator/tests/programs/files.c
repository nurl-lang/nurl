#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
int main(int n_args, char **args) {
  // where both runs may write
  if (n_args > 1 && chdir(args[1])) return 99;
  mkdir("d", 0755);
  FILE *f = fopen("d/a", "w");
  fprintf(f, "hello\nworld\n");
  fclose(f);
  f = fopen("d/a", "r+");
  fseek(f, 6, 0);
  fputs("WORLD", f);
  fclose(f);
  char b[64];
  f = fopen("d/a", "r");
  while (fgets(b, 64, f))
    fputs(b, stdout);
  fclose(f);
  printf("ren %d\n", rename("d/a", "d/b"));
  struct stat s;
  stat("d/b", &s);
  printf("%ld\n", (long)s.st_size);
  int fd = open("d/b", O_RDWR);
  printf("tr %d\n", ftruncate(fd, 3));
  fsync(fd);
  fstat(fd, &s);
  printf("%ld\n", (long)s.st_size);
  close(fd);
  DIR *d = opendir("d");
  int n = 0;
  while (readdir(d))
    n++;
  closedir(d);
  printf("%d\n", n);
  unlink("d/b");
  printf("rm %d\n", rmdir("d"));
  char t[] = "xXXXXXX";
  fd = mkstemp(t);
  printf("%d\n", fd >= 0);
  unlink(t);
  pid_t p = fork();
  if (!p)
    _exit(7);
  int st;
  waitpid(p, &st, 0);
  printf("%d\n", WEXITSTATUS(st));
  int none = access("none", 0);
  printf("acc %d %d\n", none, errno);
  char c[99];
  printf("%s\n", getcwd(c, 99) ? "cwd" : "no");
  printf("tty %d\n", isatty(1));
}
