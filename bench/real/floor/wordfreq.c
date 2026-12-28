// floor of wordfreq: one pass over the mapped text, words folded to lower case
// eight bytes at a time into a table keyed by the word itself.
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
typedef struct { uint64_t a, b; long n; } W;   // words here are at most 16 bytes
static int by(const void *x, const void *y) { const W *a = x, *b = y; return a->n != b->n ? (a->n < b->n ? 1 : -1) : memcmp(a, b, 16); }
int main(int c, char **v) {
  int fd = open(v[1], O_RDONLY); struct stat st; fstat(fd, &st);
  const unsigned char *d = mmap(0, st.st_size + 32, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0), *e = d + st.st_size;
  static unsigned char k[256]; for (int i = '0'; i <= '9'; i++) k[i] = 1; for (int i = 'a'; i <= 'z'; i++) k[i] = k[i - 32] = 1;
  uint32_t cap = 1 << 19, words = 0, n = 0; W *t = calloc(cap, sizeof *t);
  for (const unsigned char *p = d; p < e;) {
    while (p < e && !k[*p]) p++;
    if (p >= e) break;
    const unsigned char *q = p; while (k[*p]) p++;
    uint64_t a, b = 0; long l = p - q; memcpy(&a, q, 8);
    if (l < 8) a &= (1ull << 8 * l) - 1; else { memcpy(&b, q + 8, 8); b &= l < 16 ? (1ull << 8 * (l - 8)) - 1 : ~0ull; }
    a |= (a & 0x4040404040404040ull) >> 1; b |= (b & 0x4040404040404040ull) >> 1;
    uint32_t i = (a * 0x9E3779B97F4A7C15ull ^ b * 0xff51afd7ed558ccdull) >> 45;
    while (t[i].n && (t[i].a != a || t[i].b != b)) i = (i + 1) & (cap - 1);
    if (!t[i].n) { t[i].a = a; t[i].b = b; n++; }
    t[i].n++; words++;
  }
  uint32_t j = 0; for (uint32_t i = 0; i < cap; i++) if (t[i].n) t[j++] = t[i];
  printf("%u words, %u distinct\n", words, n);
  for (int r = 0; r < 10; r++) { uint32_t m = r; for (uint32_t i = r + 1; i < n; i++) if (by(&t[i], &t[m]) < 0) m = i; W x = t[r]; t[r] = t[m]; t[m] = x; printf("%.16s %ld\n", (char *)&t[r], t[r].n); }
  return 0;
}
