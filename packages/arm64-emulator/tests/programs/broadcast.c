// One thread wakes many that wait for a condition, again and again.
#include <pthread.h>
#include <stdio.h>
static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t c = PTHREAD_COND_INITIALIZER, d = PTHREAD_COND_INITIALIZER;
static int round_, waiting, sum;
static void *worker(void *p) {
  for (int r = 1; r <= 50; r++) {
    pthread_mutex_lock(&m);
    if (++waiting == 6) pthread_cond_signal(&d);
    while (round_ < r) pthread_cond_wait(&c, &m);
    sum++;
    pthread_mutex_unlock(&m);
  }
  return 0;
}
int main(void) {
  pthread_t t[6];
  for (int i = 0; i < 6; i++) pthread_create(&t[i], 0, worker, 0);
  for (int r = 1; r <= 50; r++) {
    pthread_mutex_lock(&m);
    while (waiting < 6) pthread_cond_wait(&d, &m);
    waiting = 0;
    round_ = r;
    pthread_cond_broadcast(&c);
    pthread_mutex_unlock(&m);
  }
  for (int i = 0; i < 6; i++) pthread_join(t[i], 0);
  printf("%d\n", sum);
}
