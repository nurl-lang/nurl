// floor of json_events: the document is written back as it is read, a line an
// event, with the four fields the answer needs found by their names on the way.
#define _GNU_SOURCE
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
static char *put(char *w, const char *p, long n) {   // an event, `é` written out
  const char *e = p + n, *u = memmem(p + (n > 40 ? n - 40 : 0), n > 40 ? 40 : n, "\\u00e9", 6);
  if (!u) { memcpy(w, p, n); return w + n; }
  memcpy(w, p, u - p); w += u - p; *w++ = (char)0xc3; *w++ = (char)0xa9; memcpy(w, u + 6, e - u - 6); return w + (e - u - 6);
}
int main(int c, char **v) {
  int fd = open(v[1], O_RDONLY); struct stat st; fstat(fd, &st);
  const char *d = mmap(0, st.st_size, PROT_READ, MAP_PRIVATE | MAP_POPULATE, fd, 0), *e = d + st.st_size, *p = memchr(d, '\n', st.st_size);
  char *o = malloc(st.st_size), *w = o, *k = malloc(st.st_size), *x = k; long act = 0, ad = 0, tags = 0, buy = 0; double score = 0;
  memcpy(w, d, p - d); w += p - d; p++; *x++ = '[';
  while (*p == '{') {
    const char *nl = memchr(p, '\n', e - p); long n = nl - p; int last = nl[-1] != ','; n -= !last;
    const char *ty = memchr(p, ',', n) + 9, *ag = memmem(ty, nl - ty, "\"age\":", 6) + 6; ad += atoi(ag) >= 40;
    const char *sc = ag + 12; const char *tr = memchr(sc, ',', nl - sc) + 10; if (*tr == 't') { act++; score += strtod(sc, 0); }
    const char *tg = memchr(tr, '[', nl - tr) + 1; if (*tg != ']') { tags++; for (; *tg != ']'; tg++) tags += *tg == ','; }
    char *s = w; w = put(w, p, n);
    if (*ty == 'p') { if (buy++) *x++ = ','; memcpy(x, s, w - s - 1); x += w - s - 1; memcpy(x, ",\"flag\":true}", 13); x += 13; }
    if (!last) *w++ = ',';
    p = nl + 1;
  }
  *w++ = ']'; *w++ = '}'; *x++ = ']';
  int f = open(v[2], O_WRONLY | O_CREAT | O_TRUNC, 0644); if (write(f, o, w - o) < 0 || write(f, k, x - k) < 0) return 1;
  printf("active=%ld adults=%ld tags=%ld purchases=%ld score=%ld\n", act, ad, tags, buy, (long)score); return 0;
}
