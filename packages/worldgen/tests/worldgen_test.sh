#!/bin/sh
# packages/worldgen — the checks of tests/check.nu, once as they are and once with
# the sanitizers. Run from the package dir:  ./tests/worldgen_test.sh
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t worldgen.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
# (what the pictures of tests/look.nu are drawn with)
for d in pathtrace bvh; do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; done
$NURL tests/check.nu "$WORK/check" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
"$WORK/check" || exit 1
# (a toolchain without the sanitizers cannot build even this)
echo '@ main → i { ^ 0 }' >"$WORK/empty.nu"
if NURL_SAN=1 $NURL "$WORK/empty.nu" "$WORK/empty" >/dev/null 2>&1; then
    NURL_SAN=1 $NURL tests/check.nu "$WORK/san" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; echo "FAIL to build with the sanitizers"; exit 1; }
    ASAN_OPTIONS=symbolize=0 "$WORK/san" >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers"
else echo "skip the sanitizers: this toolchain has none"; fi
