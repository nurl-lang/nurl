#!/bin/sh
# ============================================================
#  What H.264 decoding costs, in instructions for a macroblock, against the
#  number below. Instructions and not time: they are the same on every
#  machine and every run, so a few percent show.
#
#    tests/cost_gate.sh           compare
#    tests/cost_gate.sh --show    and list where they go
#
#  Needs valgrind. When a change costs more on purpose, or less, the number
#  is changed with it.
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

# (An installed NURL compiles with the zig it brings, whose LLVM is another: this
# is 0.106.0's number.)
EXPECT=11850
if [ -n "${NURL:-}" ]; then [ "$NURL" = "$REPO_ROOT/nurl.sh" ] || EXPECT=12450;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; EXPECT=12450; fi

# 24 pictures of 320 x 240: 300 macroblocks each, I, P and B, CABAC, 8 x 8
# transform.
CLIP=tests/data/h264_cost.mp4
MACROBLOCKS=7200
SLACK=4 # percent

command -v valgrind >/dev/null 2>&1 || { echo "cost gate: needs valgrind"; exit 0; }
WORK="$(mktemp -d -t videocost.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
if ! NURL_SPLIT=0 $NURL tests/cost.nu "$WORK/cost" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL tests/cost.nu does not build"; tail -6 "$WORK/build.err"; exit 1
fi
count() { # runs through the clip
    valgrind --tool=callgrind --callgrind-out-file="$WORK/out.$1" "$WORK/cost" "$CLIP" "$1" 2>&1 |
        sed -n 's/.*Collected : *//p'
}
one=$(count 1); four=$(count 4)
if [ -z "$one" ] || [ -z "$four" ]; then echo "FAIL valgrind counted nothing"; exit 1; fi
cost=$(( (four - one) / (3 * MACROBLOCKS) ))
[ "${1:-}" = "--show" ] && callgrind_annotate "$WORK/out.4" 2>/dev/null | grep -E '^ *[0-9,]+ \(' | head -30
if [ $((cost * 100)) -gt $((EXPECT * (100 + SLACK))) ]; then
    echo "FAIL $cost instructions a macroblock, expected $EXPECT (and $SLACK % more at most)"; exit 1
fi
echo "PASS $cost instructions a macroblock, expected $EXPECT"
[ $((cost * 100)) -lt $((EXPECT * (100 - SLACK))) ] && echo "     (write the new number into tests/cost_gate.sh)"
exit 0
