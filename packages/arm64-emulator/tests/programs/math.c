#include <complex.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
int main() {
  for (int i = -20; i < 20; i++) {
    double x = i * 0.37 + 0.1;
    printf("%.17g %.17g %.17g %.17g %.9g %a\n", sin(x), exp(x), atan2(x, 2), cbrt(x),
           powf(fabsf((float)x), 1.7f), tan(x));
  }
  printf("%g %g %g %d %ld %lu\n", strtod("1.7976931348623157e308", 0), strtod("4.9e-324", 0),
         fmod(-7.5, 2), (int)-3.9, lrint(2.5), (unsigned long)1e19);
  printf("%.3f %e %Lf %.30f\n", 3.14159, 1e-300, (long double)1.25L, 0.1);
  double complex z = csqrt(-1 + 2 * I);
  printf("%g %g\n", creal(z), cimag(z));
  float s = 0;
  for (int i = 1; i < 1000; i++)
    s += 1.0f / i;
  printf("%.9g\n", s);
  return isnan(NAN) ? 0 : 1;
}
