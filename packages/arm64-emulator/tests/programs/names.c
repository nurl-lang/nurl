// Names and descriptors where the easy answer is the wrong one.
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <sys/select.h>
#include <sys/sendfile.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>
static void say(const char *what, long r) { printf("%s %ld %d\n", what, r, r < 0 ? errno : 0); }
static void put(const char *name, const char *text) {
  int fd = open(name, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  write(fd, text, strlen(text));
  close(fd);
}
static void show(const char *name) {
  char b[64];
  int fd = open(name, O_RDONLY);
  int n = fd < 0 ? -1 : read(fd, b, 63);
  b[n < 0 ? 0 : n] = 0;
  printf("%s: %d \"%s\"\n", name, n, b);
  if (fd >= 0) close(fd);
}
int main(int n, char **v) {
  if (n > 1 && chdir(v[1])) return 99;
  struct stat s;
  char b[64] = {0};
  // paths
  mkdir("a", 0755);
  mkdir("a/b", 0755);
  put("a/file", "in a");
  put("file", "at the top");
  symlink("a/b", "link");
  show("link/../file");
  say("missing/..", open("missing/../file", O_RDONLY));
  say("file/", open("file/", O_RDONLY));
  say("file/ trunc", open("file/", O_RDWR | O_TRUNC));
  show("file");
  say("new/", open("new/", O_RDWR | O_CREAT, 0644));
  say("mkdir new/", mkdir("new/", 0755));
  say("empty", open("", O_RDONLY));
  say("chdir empty", chdir(""));
  say("stat empty", stat("", &s));
  say("a directory for writing", open("a", O_RDWR));
  say("a file as a directory", open("file", O_RDONLY | O_DIRECTORY));
  say("nofollow", open("link", O_RDONLY | O_NOFOLLOW));
  say("w ok", access("file", W_OK));
  // stat by descriptor
  int fd = open("file", O_RDWR);
  s.st_size = 0;
  say("empty path", fstatat(fd, "", &s, AT_EMPTY_PATH));
  printf("%ld\n", (long)s.st_size);
  // truncation is seen by who has it open
  int other = open("file", O_RDWR | O_TRUNC);
  fstat(fd, &s);
  printf("size %ld read %zd\n", (long)s.st_size, read(fd, b, 9));
  close(other);
  // appending asked for afterwards
  put("log", "one ");
  int log = open("log", O_RDWR);
  int same = dup(log);
  say("setfl", fcntl(log, F_SETFL, O_APPEND));
  write(same, "two", 3);
  printf("append %d\n", !!(fcntl(same, F_GETFL) & O_APPEND));
  close(log);
  close(same);
  show("log");
  // set by a child, seen by the parent
  put("log", "abc");
  log = open("log", O_RDWR);
  if (!fork()) {
    fcntl(log, F_SETFL, O_APPEND);
    _exit(0);
  }
  wait(0);
  write(log, "Z", 1);
  close(log);
  show("log");
  // a directory that is open keeps to itself under a new name
  mkdir("before", 0755);
  int dir = open("before", O_RDONLY | O_DIRECTORY);
  rename("before", "after");
  say("sync renamed", fsync(dir));
  say("in renamed", mkdirat(dir, "inner", 0755));
  say("there", access("after/inner", F_OK));
  // and when a child gives it one, and makes another of the old name
  if (!fork()) {
    rename("after", "later");
    mkdir("after", 0755);
    _exit(0);
  }
  wait(0);
  say("still mine", mkdirat(dir, "mine", 0755));
  say("in the renamed", access("later/mine", F_OK));
  say("not in the new", access("after/mine", F_OK));
  close(dir);
  // sendfile from before the beginning
  int in = open("log", O_RDONLY);
  off_t bad = -1;
  say("sendfile", sendfile(1, in, &bad, 1));
  close(in);
  in = open("log", O_WRONLY);
  bad = 0;
  say("sendfile from the write-only", sendfile(1, in, &bad, 1));
  close(in);
  say("create a directory by open", open("made", O_RDWR | O_CREAT | O_DIRECTORY, 0755));
  say("and there is none", access("made", F_OK));
  symlink("nowhere/", "slash");
  say("create through a link to a directory", open("slash", O_WRONLY | O_CREAT, 0644));
  dir = open(".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
  say("cloexec", fcntl(dir, F_GETFD));
  close(dir);
  // what a poll says of a side that is gone, and of a descriptor that is none
  int q[2];
  pipe(q);
  close(q[1]);
  struct pollfd pf[2] = {{q[0], 0}, {q[1], POLLIN}};
  int pr = poll(pf, 2, 0);
  printf("poll %d %x %x\n", pr, pf[0].revents, pf[1].revents);
  close(q[0]);
  pipe(q);
  close(q[0]);
  pf[0] = (struct pollfd){q[1], POLLOUT};
  pr = poll(pf, 1, 0);
  printf("poll %d %x\n", pr, pf[0].revents);
  close(q[1]);
  // the reading end of a pipe nobody writes to: to read, not to write
  pipe(q);
  close(q[1]);
  fd_set rd, wr;
  FD_ZERO(&rd);
  FD_ZERO(&wr);
  FD_SET(q[0], &wr);
  struct timeval now = {0, 0};
  int sw = select(q[0] + 1, 0, &wr, 0, &now);
  FD_SET(q[0], &rd);
  now = (struct timeval){0, 0};
  int sr = select(q[0] + 1, &rd, 0, 0, &now);
  printf("select %d %d\n", sw, sr);
  close(q[0]);
  fd_set odd;
  FD_ZERO(&odd);
  FD_SET(40, &odd);
  struct timeval soon = {0, 1000};
  say("select on none", select(41, 0, 0, &odd, &soon));
  // not to wait, asked for afterwards
  int ev = eventfd(0, 0);
  printf("flags %x", fcntl(ev, F_GETFL) & O_NONBLOCK);
  fcntl(ev, F_SETFL, O_NONBLOCK);
  printf(" %x\n", fcntl(ev, F_GETFL) & O_NONBLOCK ? 1 : 0);
  unsigned long long none;
  say("empty eventfd", read(ev, &none, 8));
  close(ev);
  // opened through a link that then gets another name
  mkdir("real", 0755);
  symlink("real", "via");
  dir = open("via", O_RDONLY | O_DIRECTORY);
  rename("via", "other");
  say("link renamed", mkdirat(dir, "one", 0755));
  rename("real", "really");
  mkdir("real", 0755);
  mkdirat(dir, "two", 0755);
  say("in the opened", access("really/two", F_OK));
  say("not in the new", access("real/two", F_OK));
  close(dir);
  // one that another takes the place of, and one that is removed
  mkdir("src", 0755);
  mkdir("dst", 0755);
  dir = open("dst", O_RDONLY | O_DIRECTORY);
  rename("src", "dst");
  say("in the replaced", mkdirat(dir, "x", 0755));
  say("sync replaced", fsync(dir));
  close(dir);
  dir = open("dst", O_RDONLY | O_DIRECTORY);
  rmdir("dst");
  mkdir("dst", 0755);
  say("in the removed", mkdirat(dir, "x", 0755));
  close(dir);
  int ends[2];
  pipe(ends);
  printf("ends %d %d\n", fcntl(ends[0], F_GETFL) & O_ACCMODE, fcntl(ends[1], F_GETFL) & O_ACCMODE);
  // the other permissions
  chdir(".//./");
  say("x of data", access("file", X_OK));
  say("rw", access("file", R_OK | W_OK));
  say("x of dir", access("a", R_OK | X_OK));
  // renames, of itself and of the directory above
  say("rename self", rename("file", "file"));
  write(fd, "kept", 4);
  close(fd);
  show("file");
  fd = open("a/file", O_RDWR);
  rename("a", "moved");
  write(fd, "IN", 2);
  close(fd);
  show("moved/file");
  // the kinds in a directory
  DIR *d = opendir("moved");
  int dirs = 0, files = 0;
  for (struct dirent *e; (e = readdir(d));) dirs += e->d_type == DT_DIR, files += e->d_type == DT_REG;
  closedir(d);
  printf("%d directories, %d files\n", dirs, files);
  // what was moved before an element failed counts
  fd = open("file", O_RDWR);
  struct iovec io[2] = {{b, 1}, {(void *)-4096, 4}};
  say("readv", readv(fd, io, 2));
  say("position", lseek(fd, 0, SEEK_CUR));
  say("preadv", preadv(fd, io, 2, 0));
  close(fd);
  int p[2];
  pipe(p);
  write(p[1], "x", 1);
  struct iovec one[2] = {{b, 1}, {b + 1, 1}};
  say("pipe readv", readv(p[0], one, 2));
  // descriptors
  d = opendir(".");
  say("sync names", fsync(dirfd(d)));
  closedir(d);
  say("dupfd", fcntl(1, F_DUPFD, 1 << 30));
  int e = eventfd(3, EFD_NONBLOCK), f = dup(e);
  unsigned long long x = 4;
  write(f, &x, 8);
  read(e, &x, 8);
  say("shared count", x);
  say("empty now", read(f, &x, 8));
  x = 1ull << 63;
  write(e, &x, 8);
  say("no room", write(f, &x, 8));
  x = 0;
  read(f, &x, 8);
  printf("%llx\n", x);
  fflush(stdout);
  // a child takes what the parent waits for
  int g = eventfd(0, 0);
  if (!fork()) {
    x = 5;
    write(g, &x, 8);
    _exit(0);
  }
  read(g, &x, 8);
  say("from the child", x);
  wait(0);
  // one that has ended comes before one that runs
  int hold[2];
  pipe(hold);
  pid_t done = fork();
  if (!done) _exit(3);
  waitid(P_PID, done, &(siginfo_t){0}, WEXITED | WNOWAIT);
  pid_t runs = fork();
  if (!runs) {
    close(hold[1]);
    read(hold[0], b, 1);
    _exit(4);
  }
  int st = 0;
  pid_t got = 0;
  while (!(got = waitpid(-1, &st, WNOHANG))) usleep(1000);
  printf("%d %d\n", got == done, WEXITSTATUS(st));
  close(hold[1]);
  waitpid(runs, &st, 0);
  printf("%d\n", WEXITSTATUS(st));
}
