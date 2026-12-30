#!/usr/bin/env bash
# ============================================================
#  tests/holes_test.sh — a package's soundness probes. Each
#  tests/holes/*.nu is SAFE code reaching for memory it does not own
#  through the package. It says how it is stopped:
#
#    // REFUSED: <text>   the compiler refuses it, with that one error, in the
#                         probe's own line; and the same probe with every
#                         function `unsafe` builds, so that nothing else is
#                         wrong with it (a name private to its file, which no
#                         word opens, has no such second half)
#    // RUNS: <text>      it builds and stops with a bounds panic instead of
#                         reading or writing past a buffer
#
#  Run from the package dir:  ./tests/holes_test.sh [another package's dir]
# ============================================================
set -u
cd "${1:-$(dirname "$0")/..}" || exit 1
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t gpu-holes.XXXXXX)"
# (the probe opened up is built beside src/, where its imports are found)
OPEN="tests/holes/.open.$$.nu"
trap 'rm -rf "$WORK" "$OPEN"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }
for f in tests/holes/*.nu; do
    b="$WORK/$(basename "$f" .nu)"
    want="$(sed -n 's|^// REFUSED: ||p' "$f")"
    if grep -q '^// RUNS:' "$f"; then
        if ! $NURL "$f" "$b" >/dev/null 2>"$b.err"; then bad "$f: did not build"; continue; fi
        out=$(NURL_GPU=cpu "$b" 2>&1); rc=$?
        if [ $rc -ne 0 ] && grep -q 'index out of bounds' <<<"$out"; then ok "$f (panics)";
        else bad "$f: rc=$rc, no bounds panic"; fi
        continue
    fi
    if [ -z "$want" ]; then bad "$f: does not say what refuses it"; continue; fi
    if $NURL "$f" "$b" >/dev/null 2>"$b.err"; then bad "$f: compiled"; continue; fi
    errs="$(grep -E 'error: ' "$b.err" | grep -vE '^error: (aborting due to|compilation aborted)')"
    if [ "$(grep -c . <<<"$errs")" -ne 1 ] || [[ "$errs" != "$f:"* ]] || [[ "$errs" != *"error: "*"$want"* ]]; then
        bad "$f: not refused for: $want"; head -3 <<<"${errs:-$(tail -3 "$b.err")}" | cut -c1-200 | sed 's/^/      /'; continue
    fi
    if [[ "$want" != *"is private to the file"* ]]; then
        sed -E 's/^@ /unsafe @ /' "$f" > "$OPEN"
        if ! $NURL "$OPEN" "$b.open" >/dev/null 2>"$b.err"; then
            bad "$f: something else is wrong with it, too"; grep -m2 'error: ' "$b.err" | cut -c1-200 | sed 's/^/      /'; continue
        fi
    fi
    ok "$f: $want"
done
echo "holes: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ] && [ $PASS -gt 0 ]
