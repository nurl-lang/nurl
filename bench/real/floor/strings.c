// floor of strings: no string is made that the numbers printed do not need;
// lengths follow from digit counts, and the texts that are searched are written
// once into one buffer.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
long long nurl_put_float(char *, double);   // stdlib/runtime.o: shortest digits are its own floor
static int dg(long v) { int d = 1; while (v >= 10) { v /= 10; d++; } return d; }
static char *num(char *w, long v) { int d = dg(v); for (int i = d; i--; v /= 10) w[i] = 48 + v % 10; return w + d; }
int main(void) {
  long bytes = 0, hits = 0;
  for (long k = 0; k < 200000; k++) { int a = dg(k), b = dg(k * 7), c = dg(k % 97); bytes += a + b + c + 17; char t[24]; num(t, k * 7); hits += t[0] == '7'; hits += k % 97 % 10 == 0; }
  char *big = malloc(9000000), *w = big; for (long k = 0; k < 1000000; k++) { *w++ = 'x'; *w++ = '='; w = num(w, k); *w++ = ';'; }
  long n = w - big, cnt = 0, rep = 0; for (char *p = big; (p = memchr(p, ';', w - p)); p++) { cnt += p[-1] == '9' && p[-2] == '9'; rep += p + 1 < w; }
  long fl = 0; for (long k = 0; k < 300000; k++) { char b[40]; fl += nurl_put_float(b, k / 7.0) + 1; }
  printf("%ld %ld %ld %ld %ld\n", bytes, hits + cnt, n, n - rep, fl); return 0;
}
