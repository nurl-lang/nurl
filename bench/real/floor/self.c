// floor of self: what any compiler does with this input whatever it proves
// about it: the source read and cut into tokens, every name looked up in a
// table, and a module of the size nurlc writes put out.
// Usage: self <nurlc.nu> <module.ll> <out>
#include "io.h"
#include <stdint.h>
#include <string.h>
static char *slurp(const char *p, size_t *n) {
  FILE *f = fopen(p, "rb"); need(f && !fseek(f, 0, SEEK_END), p); long z = ftell(f); need(z > 0, p); rewind(f); *n = z;
  char *b = malloc(*n + 1); need(b && fread(b, 1, *n, f) == *n, p); b[*n] = 0; fclose(f); return b;
}
int main(int c, char **v) {
  if (c < 4) return 2;
  size_t n, m; char *s = slurp(v[1], &n);
  static struct { uint64_t h; uint32_t at, len; } tab[1 << 20];
  static unsigned char k[256];
  for (int i = 0; i < 256; i++) k[i] = (i >= '0' && i <= '9') || ((i | 32) >= 'a' && (i | 32) <= 'z') || i == '_' || i > 127;
  size_t i = 0, tokens = 0, names = 0;
  while (i < n) {
    unsigned char x = s[i];
    if (x <= ' ') { i++; continue; }
    if (x == '/' && s[i + 1] == '/') { char *e = memchr(s + i, '\n', n - i); i = e ? (size_t)(e - s) : n; continue; }
    tokens++;
    if (x == '`') { i++; while (i < n && s[i] != '`') i += s[i] == '\\' ? 2 : 1; need(i < n, "an open literal"); i++; continue; }
    if (!k[x]) { i++; continue; }
    size_t a = i; uint64_t h = 0; while (k[(unsigned char)s[i]]) h = (h ^ (unsigned char)s[i++]) * 0x9E3779B97F4A7C15ull;
    size_t j = h >> 44; while (tab[j].len && (tab[j].h != h || tab[j].len != i - a || memcmp(s + tab[j].at, s + a, i - a))) j = (j + 1) & ((1 << 20) - 1);
    if (!tab[j].len) { tab[j].h = h; tab[j].at = a; tab[j].len = i - a; names++; }
  }
  char *o = slurp(v[2], &m); FILE *f = opened(v[3]); fwrite(o, 1, m, f); closed(f);
  fprintf(stderr, "%zu tokens, %zu names, %zu bytes out\n", tokens, names, m); return 0;
}
