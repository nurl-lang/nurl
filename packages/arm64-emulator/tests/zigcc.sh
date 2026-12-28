#!/bin/sh
# tests/zigcc.sh — a compiler inside: the aarch64 zig of tests/rootfs-arm64
# compiles and links a C program in the emulator, with its child processes,
# its threads and its cache of files, and the emulator runs the result.
set -u
cd "$(dirname "$0")/.."
ROOT=tests/rootfs-arm64
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
mkdir "$WORK/tmp" "$WORK/home"
cat > "$WORK/tmp/answer.c" <<'EOF'
static int fib(int n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
void _start(void) {
  register long x0 __asm__("x0") = fib(9) + 8;
  register long x8 __asm__("x8") = 93;
  __asm__ volatile("svc #0" ::"r"(x0), "r"(x8));
}
EOF
env -i PATH=/usr/bin:/bin HOME=/tmp ZIG_LOCAL_CACHE_DIR=/tmp/a ZIG_GLOBAL_CACHE_DIR=/tmp/b \
    ./arm64-emulator --env ZIG_LOCAL_CACHE_DIR --env ZIG_GLOBAL_CACHE_DIR --root "$ROOT" --tmp "$WORK/tmp" --home "$WORK/home" --mem 2048 --fuel 100000000000 \
    "$ROOT/nurl/zig/zig" cc -target aarch64-linux-gnu -nostdlib -static -O1 -fno-sanitize=undefined \
    /tmp/answer.c -o /tmp/answer || { echo "FAIL zig cc: exit status $?"; exit 1; }
./arm64-emulator "$WORK/tmp/answer"
code=$?
[ $code = 42 ] && echo "PASS zig cc" && exit 0
echo "FAIL what zig cc made: exit status $code, not 42"
exit 1
