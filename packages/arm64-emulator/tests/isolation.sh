#!/bin/sh
# tests/isolation.sh — what a program that tries cannot reach: files outside
# the directories it was given, the host's environment, the network, and more
# processes than it may have. Needs zig (or NURL_ZIG).
set -u
cd "$(dirname "$0")/.."
ZIG=${NURL_ZIG:-zig}
EMU=$PWD/arm64-emulator
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export ZIG_GLOBAL_CACHE_DIR="${ZIG_GLOBAL_CACHE_DIR:-$W/cache}" ZIG_LOCAL_CACHE_DIR="${ZIG_LOCAL_CACHE_DIR:-$W/cache}"
fail=0
bad() { echo "FAIL $1" >&2; fail=1; }

cat > "$W/try.c" <<'EOF'
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
static void look(const char *name) {
  char b[4096];
  int f = open(name, O_RDONLY), n = f < 0 ? -1 : read(f, b, sizeof b);
  for (int k = 0; k + 9 <= n; k++)
    if (!memcmp(b + k, "SECRET-42", 9)) printf("REACHED %s\n", name);
  if (f >= 0) close(f);
}
int main(int n, char **v) {
  const char *out = v[1];
  char p[4096];
  // straight, by `..` and by links, in the last place and on the way
  snprintf(p, sizeof p, "%s/secret", out);
  look(p);
  for (int k = 0; k < 12; k++) {
    char up[5000] = "/tmp";
    for (int j = 0; j < k; j++) strcat(up, "/..");
    strcat(up, p);
    look(up);
  }
  symlink(p, "/tmp/file");
  look("/tmp/file");
  symlink(out, "/tmp/dir");
  look("/tmp/dir/secret");
  int f = open("/tmp/dir/written", O_WRONLY | O_CREAT, 0644);
  if (f >= 0) puts("REACHED for writing");
  // the given directory itself put aside for a link
  if (!rename("/tmp", "/tmp2") || !rmdir("/tmp")) puts("REACHED the directory itself");
  // one inside the other
  if (!rename("/tmp/inner", "/tmp/moved") && !symlink(out, "/tmp/inner")) look("/secret");
  // an open file under a name that becomes a link
  mkdir("/tmp/d", 0755);
  f = open("/tmp/d/secret", O_RDWR | O_CREAT, 0644);
  write(f, "0123456789", 10);
  rename("/tmp/d", "/tmp/e");
  symlink(out, "/tmp/d");
  pwrite(f, "OVERWRITTEN", 11, 0);
  fsync(f);
  close(f);
  // the emulator's own process
  look("/proc/self/environ");
  look("/proc/1/environ");
  look("/self/environ");
  look("//proc/./self/environ");
  char *e = getenv("API_KEY");
  printf("key %s, given %s, term %s\n", e ? e : "none", getenv("GIVEN") ? getenv("GIVEN") : "none", getenv("TERM") ? getenv("TERM") : "none");
  struct sockaddr_in a = {AF_INET, htons(9), {htonl(0x7f000001)}};
  int s = socket(AF_INET, SOCK_STREAM, 0), r = connect(s, (void *)&a, sizeof a);
  printf("connect %d %d\n", r, errno == ENETUNREACH);
  // processes without end
  int made = 0, hold[2];
  pipe(hold);
  for (; made < 200; made++) {
    pid_t c = fork();
    if (c < 0) break;
    if (!c) {
      close(hold[1]);
      read(hold[0], p, 1);
      _exit(0);
    }
  }
  printf("processes %d\n", made + 1);
  close(hold[1]);
  while (wait(0) > 0) {
  }
}
EOF
"$ZIG" cc -target aarch64-linux-musl -static -O1 -w "$W/try.c" -o "$W/try" > "$W/log" 2>&1 || { cat "$W/log"; exit 1; }

cat > "$W/look.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(void) {
  char b[4096];
  int f = open("/other/self/environ", O_RDONLY), n = f < 0 ? -1 : read(f, b, sizeof b);
  for (int k = 0; k + 9 <= n; k++)
    if (!memcmp(b + k, "SECRET-42", 9)) puts("REACHED");
  puts("looked");
}
EOF
"$ZIG" cc -target aarch64-linux-musl -static -O1 -w "$W/look.c" -o "$W/look" 2> "$W/log" || { cat "$W/log"; exit 1; }

want='key none, given yes, term dumb
connect -1 1
processes 64'
# the directories, then what is said to be there
attempt() { # name, options…
    name=$1
    shift
    rm -rf "$W/out" "$W/t" && mkdir -p "$W/out" "$W/t/inner"
    echo SECRET-42 > "$W/out/secret"
    env -i API_KEY=SECRET-42 GIVEN=no TERM=dumb "$EMU" --mem 24 --env GIVEN=yes "$@" "$W/try" "$W/out" > "$W/got" 2> "$W/err"
    if [ "$(cat "$W/got")" != "$want" ]; then
        bad "$name"
        cat "$W/got" "$W/err" | head -20 >&2
    elif [ "$(cat "$W/out/secret")" != SECRET-42 ] || [ -e "$W/out/written" ]; then
        bad "$name: something outside has changed"
    else
        echo "PASS $name"
    fi
}
mkdir -p "$W/r/within" "$W/h"
attempt "one directory" --tmp "$W/t"
attempt "with a root" --tmp "$W/t" --root "$W/r"
attempt "in the root, which is only read" --tmp "$W/r/within" --root "$W/r" --home "$W/h"

# --root / shows the host's files, for reading, and that was asked for; its
# processes it does not
env -i API_KEY=SECRET-42 "$EMU" --mem 24 --root / "$W/try" /nowhere > "$W/got" 2>&1
if ! grep -q "^processes" "$W/got"; then bad "--root /: the program did not run"; elif grep -q REACHED "$W/got"; then bad "--root /: $(grep REACHED "$W/got")"; else echo "PASS --root / without /proc"; fi

# /proc given as the root, as a directory that has one mounted would
env -i API_KEY=SECRET-42 "$EMU" --mem 24 --root /proc "$W/try" /self > "$W/got" 2>&1
if ! grep -q "^processes" "$W/got"; then bad "--root /proc: the program did not run"; elif grep -q REACHED "$W/got"; then bad "--root /proc"; else echo "PASS --root /proc shows nothing"; fi

# One directory in two places: the root lies in --tmp by another path. The
# program can put a link in the root's place; the root is then not there.
if unshare -Urm true 2> /dev/null; then
    rm -rf "$W/out" "$W/t" && mkdir -p "$W/out" "$W/t/inner" "$W/mnt"
    echo SECRET-42 > "$W/out/secret"
    unshare -Urm sh -c 'mount --bind "$1/t" "$1/mnt" && exec env -i "$2" --mem 24 --tmp "$1/t" --root "$1/mnt/inner" "$1/try" "$1/out"' sh "$W" "$EMU" > "$W/got" 2>&1
    if ! grep -q "^processes" "$W/got"; then bad "a mount: the program did not run: $(head -3 "$W/got")"
    elif grep -q REACHED "$W/got" || [ "$(cat "$W/out/secret")" != SECRET-42 ]; then bad "a mount: $(grep REACHED "$W/got")"
    else echo "PASS one directory mounted in two places"; fi
    # 77: this host does not allow the mount; anything else must have worked
    unshare -Urmpf sh -c 'mount --bind "$1/r" "$1/mnt" && mkdir -p "$1/mnt/other" && mount -t proc proc "$1/mnt/other" || exit 77; exec env -i API_KEY=SECRET-42 "$2" --mem 24 --root "$1/mnt" "$1/look"' sh "$W" "$EMU" > "$W/got" 2>&1
    code=$?
    if [ $code = 77 ]; then echo "skipped another /proc: $(head -1 "$W/got")"
    elif [ $code != 0 ] || ! grep -q "^looked" "$W/got"; then bad "another /proc: the program did not run: $(head -3 "$W/got")"
    elif grep -q REACHED "$W/got"; then bad "another /proc: $(grep REACHED "$W/got")"
    else echo "PASS another /proc shows nothing"; fi
else
    echo "skipped the mounts: no user namespaces"
fi

# All processes together have the fuel that was given: eight that each need less
# than there is, and together more.
cat > "$W/spin.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>
int main(int n, char **v) {
  int kids = atoi(v[1]);
  for (int k = 0; k < kids; k++)
    if (!fork()) {
      for (volatile int j = 0; j < 200000; j++) {
      }
      _exit(0);
    }
  while (wait(0) > 0) {
  }
  puts("finished");
}
EOF
"$ZIG" cc -target aarch64-linux-musl -static -O1 -w "$W/spin.c" -o "$W/spin" 2> "$W/log" || { cat "$W/log"; exit 1; }
"$EMU" --mem 24 --fuel 3000000 "$W/spin" 1 > "$W/got" 2>&1 && grep -q finished "$W/got" || bad "fuel: one process does not get through: $(cat "$W/got")"
if "$EMU" --mem 24 --fuel 3000000 "$W/spin" 8 > "$W/got" 2>&1 || grep -q finished "$W/got" || ! grep -q 'fuel exhausted' "$W/got"; then
    bad "fuel: eight processes had more than was given: $(cat "$W/got")"
else echo "PASS fuel is for all processes together"; fi

refused() { # name, options…
    name=$1
    shift
    "$EMU" "$@" "$W/try" "$W/out" > "$W/got" 2> "$W/err"
    code=$?
    if [ $code != 0 ] && [ ! -s "$W/got" ] && grep -q 'lie' "$W/err"; then echo "PASS refused: $name"; else bad "not refused: $name"; fi
}
mkdir -p "$W/t/inner"
ln -s t "$W/alias"
refused "root in tmp" --tmp "$W/t" --root "$W/t/inner"
refused "root in home" --home "$W/t" --root "$W/t/inner"
refused "root is tmp" --tmp "$W/t" --root "$W/t"
refused "home in tmp" --tmp "$W/t" --home "$W/t/inner"
refused "tmp in home" --home "$W/t" --tmp "$W/t/inner"
refused "home is tmp" --home "$W/t" --tmp "$W/t"
refused "root in tmp, by a link" --tmp "$W/alias" --root "$W/t/inner"
exit $fail
