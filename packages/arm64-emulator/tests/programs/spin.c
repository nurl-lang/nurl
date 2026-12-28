#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
static atomic_int f;
static void *w(void *p) {
  atomic_store(&f, 1);
  return 0;
}
int main() {
  pthread_t t;
  pthread_create(&t, 0, w, 0);
  while (!atomic_load(&f))
    ;
  pthread_join(t, 0);
  puts("spun");
}
