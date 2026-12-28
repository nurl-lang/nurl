#!/bin/sh
# tests/golden.sh — assemble the freestanding AArch64 guests with clang,
# run the built emulator on each, and diff stdout (byte-exact) and the
# exit code against the values committed in tests/expected/.
#
# Run from anywhere; paths are resolved from this script's location.
# Requires: clang with the AArch64 target and lld, and a built
# ./arm64-emulator (nurlpkg build).

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
GUESTS="exit42 hello arith memory stress moviall exttest flagstest msltest vechazard neontest shrntest zvatest dczid tdifftest movic14 vshifttest misc2test littest repltest shimmtest lptest sctest idx3test scshift logshift carry mull umulh pipe fork neonmul insv rev revx exclbh rorv fcvt scvtf scvtf2 moviorr lane1 midr2 sgaff addp satsub intargs"
fail=0

assemble() {
    clang --target=aarch64-linux-gnu -nostdlib -static -fuse-ld=lld "$@"
}

# the sources of one guest; stress is C plus its assembly _start
guest_srcs() {
    case "$1" in
        stress) echo "tests/guests/stress.c tests/guests/stress_start.s" ;;
        *)      echo "tests/guests/$1.s" ;;
    esac
}

if [ ! -x "$EMU" ]; then
    echo "golden.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi

for g in $GUESTS; do
    if ! assemble -o "tests/guests/$g.elf" $(guest_srcs "$g"); then
        echo "FAIL $g: clang assembly failed" >&2
        fail=1
        continue
    fi
    out=$(mktemp)
    err=$(mktemp)
    "$EMU" "tests/guests/$g.elf" >"$out" 2>"$err"
    code=$?
    want_code=$(cat "tests/expected/$g.code")
    if [ "$code" != "$want_code" ]; then
        echo "FAIL $g: exit code $code, want $want_code" >&2
        sed 's/^/  stderr: /' "$err" >&2
        fail=1
    elif ! cmp -s "$out" "tests/expected/$g.stdout"; then
        echo "FAIL $g: stdout differs:" >&2
        diff "$out" "tests/expected/$g.stdout" >&2
        fail=1
    elif [ -s "$err" ]; then
        echo "FAIL $g: unexpected stderr:" >&2
        sed 's/^/  /' "$err" >&2
        fail=1
    else
        echo "PASS $g (exit $code, stdout byte-exact)"
    fi
    rm -f "$out" "$err"
done

# The fuel stop must halt a runaway guest with a clear message.
cat > $WORK/loop.s <<'EOF'
    .global _start
    .text
_start:
    b _start
EOF
if assemble -o $WORK/loop.elf $WORK/loop.s; then
    msg=$("$EMU" --fuel 5000 $WORK/loop.elf 2>&1 >/dev/null)
    code=$?
    case "$msg" in
        *"fuel exhausted"*) ;;
        *) echo "FAIL fuel: no 'fuel exhausted' message: $msg" >&2; fail=1 ;;
    esac
    if [ "$code" = 0 ]; then
        echo "FAIL fuel: runaway guest exited 0" >&2
        fail=1
    else
        echo "PASS fuel (runaway stopped: $msg)"
    fi
else
    echo "FAIL fuel: clang assembly failed" >&2
    fail=1
fi

if [ "$fail" = 0 ]; then
    echo "golden: all guests pass"
else
    echo "golden: FAILURES" >&2
fi
exit "$fail"
