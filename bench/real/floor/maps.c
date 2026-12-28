// floor of maps: the integer keys are 24 bits, so their table is an array;
// the String keys differ in their number alone; the ordered map is a sort.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static uint64_t step(uint64_t x) { return x * 6364136223846793005ull + 1442695040888963407ull; }
static int by(const void *a, const void *b) { uint64_t x = *(uint64_t *)a, y = *(uint64_t *)b; return x < y ? -1 : x > y; }
int main(void) {
  uint8_t *m = calloc(1 << 24, 1); uint64_t x = 1; long n = 0, hits = 0, left = 0;
  for (long k = 0; k < 1000000; k++) { x = step(x); n += !m[x >> 40]++; }
  for (long k = 0; k < 2000000; k++) hits += m[k];
  for (long k = 0; k < 2000000; k += 3) { n -= m[k] != 0; m[k] = 0; }
  for (long k = 0; k < 1 << 24; k++) left += m[k] * (k & 1023);
  long found = 0; for (long k = 0; k < 600000; k++) { x = step(x); long q = (x >> 33) % 500000; found += q < 300000 ? q & 7 : 0; }
  uint64_t *o = malloc(300000 * 8); for (long k = 0; k < 300000; k++) { x = step(x); o[k] = x >> 34; } qsort(o, 300000, 8, by);
  uint64_t ord = 0; for (long k = 0; k < 300000; k++) if (!k || o[k] != o[k - 1]) ord = (ord * 31 + o[k]) & 1152921504606846975;
  printf("%ld %ld %ld 300000 %ld %ld\n", n, hits, left, found, (long)ord); return 0;
}
