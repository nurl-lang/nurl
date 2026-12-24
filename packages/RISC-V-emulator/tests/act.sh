#!/usr/bin/env bash
# The official RISC-V architecture tests (riscv-arch-test), all of those for
# what tests/act/ says this machine is.
#
#   tests/act.sh RISCV_ARCH_TEST_CHECKOUT RUNNER [OPTION…]
#
# The framework builds the tests and has the Sail model say what the right
# answers are; that takes a clang with lld, `uv` and `sail_riscv_sim` on the
# path. RUNNER is tests/bare.nu, built: it runs one test and says by its exit
# status whether the test found an answer wrong.
set -uo pipefail
SRC=${1:?usage: act.sh CHECKOUT RUNNER [OPTION…]}; shift
RUN="$*"
: "${RUN:?usage: act.sh CHECKOUT RUNNER [OPTION…]}"
CONFIG=$(cd "$(dirname "$0")/act" && pwd)/test_config.yaml
JOBS=${JOBS:-$(nproc)}
if ! make -C "$SRC" CONFIG_FILES="$CONFIG" -j"$JOBS" > "$SRC/build.log" 2>&1; then
    tail -40 "$SRC/build.log"; echo "act.sh: the tests do not build"; exit 1
fi
one() { # RUNNER ELF
    local said rc
    # shellcheck disable=SC2086
    said=$(timeout 60 $1 "$2" 2>&1); rc=$?
    [ $rc = 0 ] && echo ok || echo "FAIL $(basename "$2") (exit $rc) $(echo "$said" | tr '\n' ' ' | cut -c1-400)"
}
export -f one
said=$(find "$SRC/work/riscv-emulator/elfs" -name '*.elf' -print0 | sort -z | xargs -0 -P"$JOBS" -I{} bash -c 'one "$1" "$2"' _ "$RUN" {})
all=$(printf '%s\n' "$said" | grep -c .) good=$(printf '%s\n' "$said" | grep -c '^ok$')
printf '%s\n' "$said" | grep -v '^ok$'
echo "architecture tests: $good of $all pass"
[ "$all" -gt 0 ] && [ "$good" = "$all" ]
