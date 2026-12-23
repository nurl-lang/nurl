#!/usr/bin/env bash
# riscv-tests' user-level suites, as Linux user programs.
#
#   tests/riscv_tests.sh EMULATOR RISCV_TESTS_CHECKOUT [OUTPUT DIR]
#
# Needs a clang that can target RISC-V and lld.
set -uo pipefail
EMU=${1:?usage: riscv_tests.sh EMULATOR CHECKOUT [OUT]}
SRC=${2:?usage: riscv_tests.sh EMULATOR CHECKOUT [OUT]}
OUT=${3:-$(mktemp -d)}
HERE=$(cd "$(dirname "$0")" && pwd)
CLANG=${CLANG:-clang}
mkdir -p "$OUT"
n=0 bad=0
for suite in rv64ui rv64um rv64ua rv64uf rv64ud rv64uc; do
    for t in "$SRC/isa/$suite"/*.S; do
        name=$suite-$(basename "$t" .S)
        # -N: text and data in one writable, executable segment, which
        # fence_i and the self-modifying tests write to
        if ! "$CLANG" --target=riscv64-unknown-elf -march=rv64gc -mabi=lp64d -mno-relax -static -nostdlib -fuse-ld=lld -Wl,-N \
            -Wl,-Ttext=0x10000 -I"$HERE/env/user" -I"$SRC/isa/macros/scalar" "$t" -o "$OUT/$name" 2> "$OUT/$name.log"; then
            echo "FAIL $name does not build: $(head -1 "$OUT/$name.log")"; bad=$((bad + 1)); continue
        fi
        n=$((n + 1))
        $EMU --fuel 100000000 "$OUT/$name" > "$OUT/$name.out" 2>&1; rc=$?
        [ $rc = 0 ] || { echo "FAIL $name (exit $rc) $(head -c 200 "$OUT/$name.out")"; bad=$((bad + 1)); }
    done
done
echo "riscv-tests, user level: $((n - bad)) of $n pass"
[ $bad = 0 ]
