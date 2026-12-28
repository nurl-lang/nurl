#!/bin/sh
# tests/programs.sh — C and C++ programs, linked with musl by zig, run by the
# emulator and by QEMU: the same output and the same exit status. With the
# programs of ../RISC-V-emulator/tests/bench/ when that package is there.
# Needs zig (or NURL_ZIG) and qemu-aarch64.
set -u
cd "$(dirname "$0")/.."
ZIG=${NURL_ZIG:-zig}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export WORK ZIG EMU="$PWD/arm64-emulator"
export ZIG_GLOBAL_CACHE_DIR="${ZIG_GLOBAL_CACHE_DIR:-$WORK/cache}" ZIG_LOCAL_CACHE_DIR="${ZIG_LOCAL_CACHE_DIR:-$WORK/cache}"

cat > "$WORK/one.sh" <<'EOF'
src=$1
name=$(basename "${src%.*}")
d=$WORK/$name
mkdir -p "$d/tmp" "$d/theirs.tmp"
case $src in *.cpp) cc=c++ ;; *) cc=cc ;; esac
if ! "$ZIG" $cc -target aarch64-linux-musl -static -O2 -w "$src" -o "$d/program" -lm > "$d/log" 2>&1; then
    echo "FAIL $name: does not compile"; head -5 "$d/log"; exit 1
fi
cd "$d" || exit 1
# our own programs are told where to write; the others take no argument
case $src in tests/programs/*) dir=/tmp ;; *) dir= ;; esac
timeout 120 env -i "$EMU" --fuel 20000000000 --mem 256 --tmp "$d/tmp" ./program $dir > ours 2> err < /dev/null
a=$?
timeout 120 env -i "$(command -v qemu-aarch64)" ./program ${dir:+"$d/theirs.tmp"} > theirs 2> /dev/null < /dev/null
b=$?
if [ $a != 124 ] && [ $b != 124 ] && [ $a = $b ] && cmp -s ours theirs; then echo "PASS $name"; else
    echo "FAIL $name: exit status $a, QEMU $b"; diff ours theirs | head -5; head -5 err; exit 1
fi
EOF
# the first one fills the compiler's cache for the others
sh "$WORK/one.sh" tests/programs/math.c && sh "$WORK/one.sh" tests/programs/cxx.cpp || exit 1
ls tests/programs/* ../RISC-V-emulator/tests/bench/*.c 2> /dev/null | grep -v 'math\.c$\|cxx\.cpp$\|json_parse\.c$' |
    xargs -P "$(($(nproc) / 2 + 1))" -n 1 sh "$WORK/one.sh"
