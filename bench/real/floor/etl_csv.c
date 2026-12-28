// floor of etl_csv: one pass over the mapped file; the keys are numbers behind
// a fixed prefix, so the two maps are arrays.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
static double pr[10000]; static char pp[10000], cc[100000]; static int o[10000];
static int by(const void *a, const void *b) { int x = *(int *)a, y = *(int *)b; return pr[x] > pr[y] ? -1 : pr[x] < pr[y] ? 1 : x - y; }
int main(int c, char **v) {
  int fd = open(v[1], O_RDONLY); struct stat st; fstat(fd, &st);
  const char *d = mmap(0, st.st_size, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0), *e = d + st.st_size, *p = memchr(d, '\n', st.st_size) + 1;
  long rows = 0, kept = 0, np = 0, nc = 0;
  while (p < e) {
    const char *q = memchr(p, ',', e - p) + 6; int cu = 0; for (; *q != ','; q++) cu = cu * 10 + *q - 48;
    q += 5; int sk = 0; for (; *q != ','; q++) sk = sk * 10 + *q - 48;
    int qty = 0; for (q++; *q != ','; q++) qty = qty * 10 + *q - 48;
    long cents = 0; for (q++; *q != ','; q++) if (*q != '.') cents = cents * 10 + *q - 48;
    rows++;
    if ((q[1] == 'F' && q[2] == 'I') || (q[1] == 'S' && q[2] == 'E') || (q[1] == 'N' && q[2] == 'O') || (q[1] == 'D' && q[2] == 'K')) { kept++; pr[sk] += qty * (cents / 100.0); np += !pp[sk]; pp[sk] = 1; nc += !cc[cu]; cc[cu] = 1; }
    p = memchr(q, '\n', e - q) + 1;
  }
  int n = 0; for (int i = 0; i < 10000; i++) if (pp[i]) o[n++] = i;
  qsort(o, n, sizeof *o, by); FILE *f = fopen(v[2], "w"); fputs("product,revenue\n", f);
  for (int i = 0; i < n; i++) { char b[40]; int k = 15; do snprintf(b, sizeof b, "%.*g", k++, pr[o[i]]); while (strtod(b, 0) != pr[o[i]]); fprintf(f, "sku-%04d,%s\n", o[i], b); }
  fclose(f); printf("rows=%ld kept=%ld products=%ld customers=%ld\n", rows, kept, np, nc); return 0;
}
