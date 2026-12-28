#include <pthread.h>
#include <semaphore.h>
#include <stdatomic.h>
#include <stdio.h>
static pthread_mutex_t m = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t c = PTHREAD_COND_INITIALIZER;
static long n;
static atomic_long a;
static int ready;
static sem_t s;
static void *w(void *p) {
  for (int i = 0; i < 20000; i++) {
    pthread_mutex_lock(&m);
    n++;
    pthread_mutex_unlock(&m);
    atomic_fetch_add(&a, 2);
  }
  pthread_mutex_lock(&m);
  ready++;
  pthread_cond_signal(&c);
  pthread_mutex_unlock(&m);
  sem_wait(&s);
  return (void *)((long)p * 2);
}
int main() {
  pthread_t t[8];
  sem_init(&s, 0, 0);
  for (long i = 0; i < 8; i++)
    pthread_create(t + i, 0, w, (void *)i);
  pthread_mutex_lock(&m);
  while (ready < 8)
    pthread_cond_wait(&c, &m);
  pthread_mutex_unlock(&m);
  for (int i = 0; i < 8; i++)
    sem_post(&s);
  long r = 0;
  for (int i = 0; i < 8; i++) {
    void *v;
    pthread_join(t[i], &v);
    r += (long)v;
  }
  printf("%ld %ld %ld\n", n, (long)a, r);
}
