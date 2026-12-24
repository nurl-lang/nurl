#!/usr/bin/env bash
# The encoder's test: instructions of every form, disassembled by LLVM and
# compared with what they were meant to be; and the arena's, which runs code.
# Needs clang and llvm-objdump.
set -euo pipefail
PKG=$(cd "$(dirname "$0")/.." && pwd)
cd "$PKG"
# in the language's repository its own toolchain, elsewhere an installed one
if [ -z "${NURL:-}" ]; then
    if [ -x ../../nurl.sh ]; then
        NURL=$(cd ../.. && pwd)/nurl.sh
        export NURL_STDLIB=${NURL_STDLIB:-$(cd ../.. && pwd)}
    else
        NURL=nurl
    fi
fi
OUT=${X64_TEST_OUT:-$PKG/build}
OBJDUMP=${OBJDUMP:-$(command -v llvm-objdump || ls /usr/bin/llvm-objdump-* /opt/llvm/bin/llvm-objdump 2> /dev/null | head -1)}
mkdir -p "$OUT"
"$NURL" tests/arena_test.nu "$OUT/arena_test" > "$OUT/build.log" 2>&1 || { cat "$OUT/build.log"; exit 1; }
"$OUT/arena_test"
"$NURL" tests/x64_test.nu "$OUT/x64_test" > "$OUT/build.log" 2>&1 || { cat "$OUT/build.log"; exit 1; }
"$OUT/x64_test" "$OUT/code.bin" "$OUT/want.txt"
printf '.incbin "%s"\n' "$OUT/code.bin" > "$OUT/code.s"
"${CLANG:-clang}" -c "$OUT/code.s" -o "$OUT/code.o"
"$OBJDUMP" -d -M intel --print-imm-hex --no-show-raw-insn "$OUT/code.o" \
    | sed -n 's/^ *[0-9a-f]*:[[:space:]]*//p' | sed 's/[[:space:]]*#.*//; s/\t/ /g; s/  */ /g; s/ *$//' > "$OUT/got.txt"
if diff "$OUT/want.txt" "$OUT/got.txt" > "$OUT/diff.txt"; then
    echo "x64: $(wc -l < "$OUT/want.txt") instructions encode as meant"
else
    head -20 "$OUT/diff.txt"
    echo "x64: some instructions do not encode as meant"
    exit 1
fi
