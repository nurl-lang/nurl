// floor of etl_log: the file mapped, each line's five fields found by memchr
// from both ends, one open-addressed table of paths that point into the map.
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
typedef struct { const char *p; uint32_t n; long hits, errors, bytes, slow, order; } S;
static S t[4096];
static int by(const void *a, const void *b) { const S *x = a, *y = b; return x->bytes < y->bytes ? 1 : x->bytes > y->bytes ? -1 : 0; }
int main(int c, char **v) {
  int fd = open(v[1], O_RDONLY); struct stat st; fstat(fd, &st);
  const char *d = mmap(0, st.st_size, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0), *e = d + st.st_size;
  long lines = 0, n = 0;
  for (const char *p = d; p < e;) {
    const char *nl = memchr(p, '\n', e - p); lines++;
    const char *q = memchr(p + 20, '"', nl - p); q = memchr(q + 1, ' ', nl - q) + 1;   // the path
    const char *u = q; uint64_t h = 0;
    while (*u != '?') h = (h ^ (unsigned char)*u++) * 0x9E3779B97F4A7C15ull;
    const char *s = memchr(u, '"', nl - u) + 2; long code = (s[0] - 48) * 100 + (s[1] - 48) * 10 + s[2] - 48, by_ = 0, ms = 0;
    for (s += 4; *s != ' '; s++) by_ = by_ * 10 + *s - 48;
    const char *m = nl; long k = 1; while (*--m != ' ') { ms += (*m - 48) * k; k *= 10; }
    uint32_t len = u - q, i = h >> 52;
    while (t[i].p && (t[i].n != len || memcmp(t[i].p, q, len))) i = (i + 1) & 4095;
    if (!t[i].p) { t[i].p = q; t[i].n = len; n++; }
    t[i].hits++; t[i].errors += code >= 400; t[i].bytes += by_; if (ms > t[i].slow) t[i].slow = ms;
    p = nl + 1;
  }
  long j = 0, total = 0; for (int i = 0; i < 4096; i++) if (t[i].p) t[j++] = t[i];
  qsort(t, n, sizeof *t, by);
  FILE *f = fopen(v[2], "w");
  for (long i = 0; i < n; i++) { fprintf(f, "%.*s\t%ld\t%ld\t%ld\t%ld\n", t[i].n, t[i].p, t[i].hits, t[i].errors, t[i].bytes, t[i].slow); total += t[i].bytes; }
  fclose(f); printf("lines=%ld paths=%ld bytes=%ld\n", lines, n, total); return 0;
}
