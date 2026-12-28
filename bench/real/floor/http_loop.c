// floor of http_loop: two threads that pass the same bytes back and forth over
// one loopback connection, the four system calls an exchange takes.
#include <arpa/inet.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
static int port;
// From fd into b until it ends in `end` (a request here is its head, a response one line of JSON).
static long whole(int fd, char *b, long room, const char *end) {
  long n = 0, r, l = strlen(end);
  while (n < room && (r = read(fd, b + n, room - n)) > 0) { n += r; if (n >= l && !memcmp(b + n - l, end, l)) return n; }
  return -1;
}
static int sent(int fd, const char *b, long n) {
  for (long r; n > 0; b += r, n -= r) if ((r = write(fd, b, n)) <= 0) return 0;
  return 1;
}
static void *client(void *u) {
  int fd = socket(AF_INET, SOCK_STREAM, 0), one = 1; struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = port, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)}; char b[4096]; long bad = 0;
  connect(fd, (void *)&a, sizeof a); setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
  for (int k = 0; k < 20000; k++) { int n = snprintf(b, sizeof b, "GET /items/%d HTTP/1.1\r\nHost: localhost\r\nAccept: application/json\r\nUser-Agent: bench\r\n\r\n", k); if (!sent(fd, b, n) || whole(fd, b, sizeof b, "e}") < 0) bad++; }
  close(fd); printf("bad=%ld\n", bad); return (void *)bad;
}
int main(void) {
  int l = socket(AF_INET, SOCK_STREAM, 0), one = 1; struct sockaddr_in a = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)}; socklen_t s = sizeof a;
  bind(l, (void *)&a, sizeof a); listen(l, 8); getsockname(l, (void *)&a, &s); port = a.sin_port; pthread_t t; pthread_create(&t, 0, client, 0);
  int c = accept(l, 0, 0); setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one); char b[4096], j[128]; long n;
  while ((n = whole(c, b, sizeof b, "\r\n\r\n")) > 0) { int id = 0; for (char *p = b + 11; *p != ' '; p++) id = id * 10 + *p - 48; int m = snprintf(j, sizeof j, "{\"id\":%d,\"name\":\"widget\",\"price\":%g,\"in_stock\":%s}", id, id / 4.0, id & 1 ? "false" : "true"); n = snprintf(b, sizeof b, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n%s", m, j); if (!sent(c, b, n)) break; }
  void *bad; pthread_join(t, &bad); return bad != 0;
}
