#!/bin/sh
# packages/model3d — FBX and USD: the checks of tests/fbx_usd_check.nu, as they
# are and with the sanitizers, and damaged copies of every fixture. Run from the
# package dir:  ./tests/fbx_usd_test.sh [rounds]
# A toolchain without the sanitizers fails; NO_SAN=1 says that it may.
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
ROUNDS="${1:-500}"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t fbx_usd.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
$NURL tests/fbx_usd_check.nu "$WORK/check" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
"$WORK/check" || exit 1
if [ "${NO_SAN:-0}" = 1 ]; then
    SAN=0; echo "skip the sanitizers (NO_SAN=1)"
else
    SAN=1
    NURL_SAN=1 $NURL tests/fbx_usd_check.nu "$WORK/san" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL the checks do not build with the sanitizers"; exit 1; }
    ASAN_OPTIONS=symbolize=0 "$WORK/san" >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers"
fi
. tests/watched.sh
if NURL_SAN=$SAN $NURL tests/fbx_usd_fuzz.nu "$WORK/fuzz" >/dev/null 2>"$WORK/err"; then
    for f in tests/fixtures/*.fbx tests/fixtures/usd/main.usda tests/fixtures/usd/parts.usda tests/fixtures/usd/flat_08.usdc; do
        watched 60 "$f" "$ROUNDS" 1 >"$WORK/fuzz.out" || { cat "$WORK/fuzz.out"; tail -30 "$WORK/fuzz.err"; echo "FAIL damaged copies of $f"; exit 1; }
        if grep -q '^slow' "$WORK/fuzz.out"; then cat "$WORK/fuzz.out"; echo "FAIL a damaged copy of $f takes long"; exit 1; fi
    done
    echo "ok   $ROUNDS damaged copies of each fixture"
else
    cat "$WORK/err"; echo "FAIL the damaged copies were not made"; exit 1
fi
