#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
int main() {
  mkdir("/tmp/d", 0755);
  FILE *f = fopen("/tmp/d/a", "w");
  fprintf(f, "hello\nworld\n");
  fclose(f);
  f = fopen("/tmp/d/a", "r+");
  fseek(f, 6, 0);
  fputs("WORLD", f);
  fclose(f);
  char b[64];
  f = fopen("/tmp/d/a", "r");
  while (fgets(b, 64, f))
    fputs(b, stdout);
  fclose(f);
  printf("ren %d\n", rename("/tmp/d/a", "/tmp/d/b"));
  struct stat s;
  stat("/tmp/d/b", &s);
  printf("%ld\n", (long)s.st_size);
  int fd = open("/tmp/d/b", O_RDWR);
  printf("tr %d\n", ftruncate(fd, 3));
  fsync(fd);
  fstat(fd, &s);
  printf("%ld\n", (long)s.st_size);
  close(fd);
  DIR *d = opendir("/tmp/d");
  int n = 0;
  while (readdir(d))
    n++;
  closedir(d);
  printf("%d\n", n);
  unlink("/tmp/d/b");
  printf("rm %d\n", rmdir("/tmp/d"));
  char t[] = "/tmp/xXXXXXX";
  fd = mkstemp(t);
  printf("%d\n", fd >= 0);
  unlink(t);
  pid_t p = fork();
  if (!p)
    _exit(7);
  int st;
  waitpid(p, &st, 0);
  printf("%d\n", WEXITSTATUS(st));
  printf("acc %d %d\n", access("/tmp/none", 0), errno);
  char c[99];
  printf("%s\n", getcwd(c, 99) ? "cwd" : "no");
  printf("tty %d\n", isatty(1));
}
