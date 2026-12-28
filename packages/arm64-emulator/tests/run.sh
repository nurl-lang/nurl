#!/usr/bin/env bash
# Builds the emulator and runs every test this machine has the parts for.
# tests/README.md says what each needs. Exits 1 when one that ran failed.
set -uo pipefail
cd "$(dirname "$0")/.."
# in the language's repository its own toolchain, elsewhere an installed one
if [ -z "${NURL:-}" ]; then
    if [ -x ../../nurl.sh ] && [ -x ../../build/nurlc ]; then
        NURL=$(cd ../.. && pwd)/nurl.sh
        export NURL_STDLIB=${NURL_STDLIB:-$(cd ../.. && pwd)}
    else
        NURL=nurl
        export NURL_STDLIB=${NURL_STDLIB:-$HOME/.nurl}
    fi
fi
export NURL
LOGS=$(mktemp -d)
trap 'rm -rf "$LOGS"' EXIT
if [ ! -e deps/a64 ]; then mkdir -p deps && ln -s ../../a64 deps/a64; fi

build() { # source, program
    "$NURL" "$1" "$2" > "$LOGS/build" 2>&1 || { cat "$LOGS/build"; exit 1; }
}
build src/main.nu ./arm64-emulator
build tests/emutest.nu "$LOGS/emutest"

failed=0
run() { # name, command…
    local name=$1
    shift
    if "$@" > "$LOGS/out" 2>&1; then
        echo "ok      $name"
    else
        echo "FAILED  $name"
        grep -v '^PASS\|^ok:' "$LOGS/out" | tail -20
        failed=1
    fi
}
have() { # name, tools and files…: is all of it here?
    local name=$1 x
    shift
    for x in "$@"; do
        if [ ! -e "$x" ] && ! command -v "$x" > /dev/null; then
            echo "skipped $name: no $x"
            return 1
        fi
    done
}

run safety tests/safety.sh
have golden clang ld.lld && run golden tests/golden.sh
have system clang ld.lld && run system tests/system.sh
# after the two above, which assemble the programs it runs
run emutest "$LOGS/emutest"
for t in tmpfs threads; do
    have $t clang ld.lld qemu-aarch64 && run $t tests/$t.sh
done
have socket clang ld.lld qemu-aarch64 python3 && run socket tests/socket.sh
have fuzz python3 clang ld.lld llvm-objdump qemu-aarch64 && run fuzz tests/fuzz.py --per-row 8
have programs "${NURL_ZIG:-zig}" qemu-aarch64 && run programs tests/programs.sh
have isolation "${NURL_ZIG:-zig}" && run isolation tests/isolation.sh
have zigcc tests/rootfs-arm64/nurl/zig/zig && run zigcc tests/zigcc.sh
have busybox qemu-aarch64 tests/alpine && run busybox tests/busybox.sh
for t in dynamic home httpfetch procmodel; do
    have $t qemu-aarch64 tests/rootfs-arm64 tests/bin/proot && run $t tests/$t.sh
done
exit $failed
