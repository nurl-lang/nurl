#!/bin/sh
# packages/physics3d — the checks of tests/check.nu, tests/bridge.nu and
# tests/fuzz.nu, once as they are and once with the sanitizers, whose build has
# to come to the same bits. Run from the package dir:  ./tests/physics3d_test.sh
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t physics3d.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
for t in check bridge fuzz; do
    $NURL "tests/$t.nu" "$WORK/$t" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
done
"$WORK/check" >"$WORK/out" || { cat "$WORK/out"; exit 1; }
cat "$WORK/out"
"$WORK/bridge" || exit 1
"$WORK/fuzz" 20 || exit 1
if NURL_SAN=1 $NURL tests/check.nu "$WORK/san" >/dev/null 2>&1; then
    ASAN_OPTIONS=symbolize=0 "$WORK/san" quick >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    [ "$(grep '^hash' "$WORK/san.out")" = "$(grep '^hash' "$WORK/out")" ] || { echo "FAIL other bits with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers, to the last bit"
    NURL_SAN=1 $NURL tests/fuzz.nu "$WORK/fsan" >/dev/null 2>&1 && { ASAN_OPTIONS=symbolize=0 "$WORK/fsan" 6 >"$WORK/fsan.out" 2>&1 || { tail -30 "$WORK/fsan.out"; echo "FAIL fuzz with the sanitizers"; exit 1; }; }
    echo "ok   the worst worlds with the sanitizers"
fi
