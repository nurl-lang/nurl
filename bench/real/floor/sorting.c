// floor of sorting: radix sorts on the keys, no comparison and no String.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static uint64_t step(uint64_t x) { return x * 6364136223846793005ull + 1442695040888963407ull; }
typedef struct { uint64_t k; uint32_t id; } R;
static void radix(R *a, R *b, long n, int bits) {
  for (int s = 0; s < bits; s += 11) { uint32_t c[2049] = {0}; for (long i = 0; i < n; i++) c[(a[i].k >> s & 2047) + 1]++; for (int i = 0; i < 2048; i++) c[i + 1] += c[i];
    for (long i = 0; i < n; i++) b[c[a[i].k >> s & 2047]++] = a[i]; R *t = a; a = b; b = t; }
  if ((bits + 10) / 11 & 1) memcpy(b, a, n * sizeof *a);
}
int main(void) {
  uint64_t x = 7; long n = 1000000, m = 200000; R *a = malloc(n * sizeof *a), *b = malloc(n * sizeof *b), *nm = malloc(m * sizeof *nm), *rc = malloc(m * sizeof *rc);
  for (long i = 0; i < n; i++) { x = step(x); a[i].k = x >> 20; } radix(a, b, n, 44);
  // names sort as their digits' text: the number left-justified in 8 digits, shorter first
  for (long i = 0; i < m; i++) { x = step(x); uint64_t v = x >> 40, w = v; int d = 1; while (w >= 10) { w /= 10; d++; } uint64_t j = v; for (int e = d; e < 8; e++) j *= 10; nm[i].k = j << 4 | d; } radix(nm, b, m, 33);
  for (long i = 0; i < m; i++) { x = step(x); rc[i].k = x >> 40; rc[i].id = i; } radix(rc, b, m, 24);
  uint64_t sum = 0; long found = 0; for (long k = 0; k < n; k += 97) sum = (sum * 31 + a[k].k) & 1152921504606846975;
  for (long k = 0; k < m; k++) { uint64_t t = a[k].k + (k & 1); long lo = 0, hi = n; while (lo < hi) { long md = lo + (hi - lo) / 2; if (a[md].k < t) lo = md + 1; else hi = md; } found += lo < n && a[lo].k == t; }
  for (long k = 0; k < m; k += 101) { sum = (sum * 31 + rc[k].id) & 1152921504606846975; sum = (sum * 31 + 5 + (nm[k].k & 15)) & 1152921504606846975; }
  printf("%ld %ld\n", (long)sum, found); return 0;
}
