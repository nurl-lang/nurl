// floor of pipeline: the stages fused into one loop each.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct { long store, units; double price; } S;
int main(void) {
  long total = 0;
  for (long r = 0; r < 20; r++) { long got = 0; for (long n = 0; n < 200000 && got < 50000; n++) if ((n + r + 3) % 3 == 0) { total += n * n % 1000; got++; } }
  S *s = malloc(500000 * sizeof *s); for (long n = 0; n < 500000; n++) s[n] = (S){n % 50, 1 + n * 7 % 11, 0.5 + n % 400};
  double rev = 0; for (long w = 0; w < 10; w++) { double a = 0; for (long i = 0; i < 500000; i++) if (s[i].store % 10 == w) a += s[i].units * s[i].price; rev += a; }
  printf("%ld %ld\n", total, (long)rev); return 0;
}
