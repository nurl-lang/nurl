#!/usr/bin/env bash
# riscv-tests on a bare machine: the p environment (machine mode, physical
# addresses) and the v environment (user mode under Sv39, with a small
# kernel that pages on demand).
#
#   tests/riscv_tests_bare.sh RUNNER RISCV_TESTS_CHECKOUT [OUTPUT DIR]
#
# RUNNER is tests/bare.nu, built, with its options. Needs a clang that can
# target RISC-V and lld.
set -uo pipefail
RUN=${1:?usage: riscv_tests_bare.sh RUNNER CHECKOUT [OUT]}
SRC=${2:?usage: riscv_tests_bare.sh RUNNER CHECKOUT [OUT]}
OUT=${3:-$(mktemp -d)}
HERE=$(cd "$(dirname "$0")" && pwd)
CLANG=${CLANG:-clang}
mkdir -p "$OUT"
# No small-data section: lld would put the v kernel's variables on the page
# of the test's own data, which that kernel compares with a copy.
FLAGS=(-msmall-data-limit=0 --target=riscv64-unknown-elf -march=rv64gc_zicntr -mabi=lp64d -mno-relax -mcmodel=medany -static -nostdlib -nostartfiles
    -fuse-ld=lld -fno-builtin -O2 -w -Dtcontrol=0x7a5 -I"$SRC/isa/macros/scalar" -I"$HERE/env/bare")
n=0 bad=0
one() { # NAME SOURCE… — build with the flags in EXTRA and run
    local name=$1; shift
    n=$((n + 1))
    if [ ! -x "$OUT/$name" ] && ! "$CLANG" "${FLAGS[@]}" "${EXTRA[@]}" "$@" -o "$OUT/$name" 2> "$OUT/$name.log"; then
        echo "FAIL $name does not build: $(head -1 "$OUT/$name.log")"; bad=$((bad + 1)); return
    fi
    $RUN "$OUT/$name" > "$OUT/$name.out" 2>&1; local rc=$?
    [ $rc = 0 ] || { echo "FAIL $name (exit $rc) $(head -c 200 "$OUT/$name.out")"; bad=$((bad + 1)); }
}
for suite in rv64ui rv64um rv64ua rv64uf rv64ud rv64uc rv64mi rv64si; do
    for t in "$SRC/isa/$suite"/*.S; do
        base=$suite-$(basename "$t" .S)
        EXTRA=(-I"$SRC/env/p" -T"$SRC/env/p/link.ld")
        case $base in
            # the hart has no physical memory protection
            rv64mi-pmpaddr) continue ;;
        esac
        one "$base-p" "$t"
        case $suite in rv64mi | rv64si) continue ;; esac
        EXTRA=(-DENTROPY=0x$(printf '%s' "$base" | md5sum | cut -c1-7) -std=gnu99 -I"$SRC/env/v" -T"$SRC/env/v/link.ld")
        one "$base-v" "$SRC/env/v/entry.S" "$SRC/env/v/string.c" "$SRC/env/v/vm.c" "$t"
    done
done
echo "riscv-tests, bare machine: $((n - bad)) of $n pass"
[ $bad = 0 ]
