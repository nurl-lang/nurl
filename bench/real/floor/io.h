// What the floors read and write by. A file that is not there, or not written
// whole, ends the program with 1.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
static inline void need(int ok, const char *what) {
  if (!ok) { perror(what); exit(1); }
}
// The whole of the file at `path`, its size in *n.
static inline const char *mapped(const char *path, size_t *n) {
  need(path != 0, "a file's name");
  struct stat st;
  int fd = open(path, O_RDONLY);
  need(fd >= 0 && fstat(fd, &st) == 0 && st.st_size > 0, path);
  void *p = mmap(0, st.st_size, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0);
  need(p != MAP_FAILED, path);
  close(fd);
  *n = st.st_size;
  return p;
}
static inline FILE *opened(const char *path) {
  need(path != 0, "a file's name");
  FILE *f = fopen(path, "wb");
  need(f != 0, path);
  return f;
}
static inline void closed(FILE *f) {
  int bad = ferror(f);
  need(fclose(f) == 0 && !bad, "write");
}
