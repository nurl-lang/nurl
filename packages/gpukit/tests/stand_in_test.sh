#!/usr/bin/env bash
# ============================================================
#  tests/stand_in_test.sh — the CUDA path with no device: the checks of this
#  package run on a stand-in for the CUDA driver (the gpu package's
#  tests/sim/cuda_sim.cc), which starts every piece of work late and ends the
#  program at the first use of memory, a module or an event that is gone.
#  What a real driver and a real device do is not proven here.
#
#  Run from the package dir:  ./tests/stand_in_test.sh
#  Env: NURL (build driver; defaults to ../../nurl.sh in a checkout)
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
if ! command -v c++ >/dev/null; then echo "SKIP: no C++ compiler"; exit 0; fi
WORK="$(mktemp -d -t gpukit-sim.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
sim="$(../gpu/tests/sim/build.sh "$WORK")" || exit 1
eval "$sim"
export XFER_TMP="$WORK" BESIDE_TURNS=30000
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); sed 's/^/    /' "$WORK/out" | tail -8; }
build() { $NURL "$1" "$2" >/dev/null 2>"$WORK/out" || { bad "build $1"; return 1; }; }
# a run: exit 0, its own verdict, and nothing left behind
run() { # label binary verdict
    timeout 300 env CUDA_SIM_COUNT=1 "$2" >"$WORK/out" 2>&1; local rc=$?
    if [ $rc -eq 0 ] && grep -q "$3" "$WORK/out" && ! grep -q "^FAIL" "$WORK/out" \
       && grep -q "left: 0 blocks, 0 modules, 0 events, 0 graphs, 0 page-locked, 0 contexts$" "$WORK/out"; then ok "$1"
    else echo "    exit $rc"; bad "$1"; fi
}

# the stand-in stops what it is there to stop
if ( cd ../gpu && $NURL tests/sim/strict.nu "$WORK/strict" >/dev/null 2>"$WORK/out" ); then
    run "a program that does nothing wrong" "$WORK/strict" '^in order'
    mkdir "$WORK/a b" && cp "$CUDA_SIM_HEADER" "$WORK/a b/k.h"
    CUDA_SIM_HEADER="$WORK/a b/k.h" run "kernels built where a path has a blank" "$WORK/strict" '^in order'
    while IFS=: read -r w say; do
        SIM_WRONG=$w CUDA_SIM_DEVICES=2 "$WORK/strict" >"$WORK/out" 2>&1; rc=$?
        if [ $rc -eq 99 ] && grep -qx "CUDA_SIM: $say" "$WORK/out"; then ok "stopped: $say ($w)"; else echo "    exit $rc"; bad "not stopped: $w"; fi
    done <<'WRONG'
padding:a write past the end of a block
page:work touched memory that is not there any more
freed:work touched memory that is not there any more
device:a kernel given another device's memory
overlap:a device copy between ranges that overlap
WRONG
else bad "build the stand-in's own check"; fi

if build tests/lifecheck.nu "$WORK/life"; then
    CUDA_SIM_DEVICES=1 run "nothing the device uses is freed" "$WORK/life" '^life|ok cuda'
    # the allocator of page-locked memory where the system locks none of ours
    CUDA_SIM_NO_REGISTER=1 run "the same with the driver's own page-locked memory" "$WORK/life" '^life|ok cuda'
    # copy 2, 6, 10 and 12 are the second of a transfer's two (the last two
    # beside a capture), 18 the second chunk of an upload through the staging
    # pair; nobody waits for the transfer of copy 12, so nothing tells of it
    for n in 2:1 6:1 10:1 12:0 18:1; do
        CUDA_SIM_FAIL_COPY=${n%:*} LIFE_COPY=${n#*:} run "copy ${n%:*} refused" "$WORK/life" '^life|ok cuda' \
            && { grep -q "CUDA_SIM: copy ${n%:*} refused" "$WORK/out" || bad "copy ${n%:*}: never refused"; }
    done
    # a device that fails: what its work has is never released
    for n in 1:life_break:0 2:copy:2 3:copy:2 4:life_break:0; do
        IFS=: read -r what brk at <<<"$n"
        CUDA_SIM_BREAK=$brk CUDA_SIM_FAIL_COPY=$at LIFE_BREAK=$what CUDA_SIM_DELAY=3000 timeout 300 "$WORK/life" >"$WORK/out" 2>&1; rc=$?
        if [ $rc -eq 0 ] && grep -q '^life|ok broken' "$WORK/out"; then ok "a device that fails ($what)"; else echo "    exit $rc"; bad "a device that fails ($what)"; fi
    done
    LIFE_COPY=0 run "no copy refused" "$WORK/life" '^life|ok cuda'
fi
for t in xfercheck:xfer piecescheck:pieces besidecheck:beside; do
    b="${t%%:*}"; build "tests/$b.nu" "$WORK/$b" && run "$b" "$WORK/$b" "^${t##*:}|ok cuda"
done
build tests/checkedcheck.nu "$WORK/checked" && run "checked kernels" "$WORK/checked" '^checked: all passed'
build tests/multidev.nu "$WORK/multidev" && CUDA_SIM_DEVICES=2 run "two devices" "$WORK/multidev" '^ALL PASS'
build tests/demo.nu "$WORK/demo" && run "demo" "$WORK/demo" 'FAIL 0$'
( cd ../gpu && $NURL tests/gpu_test.nu "$WORK/gpu" >/dev/null 2>"$WORK/out" ) || bad "build the gpu package's checks"
[ -x "$WORK/gpu" ] && run "the gpu package's checks" "$WORK/gpu" '^ALL PASS'
echo "stand-in: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
