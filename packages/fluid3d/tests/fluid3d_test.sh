#!/bin/sh
# packages/fluid3d — the checks of tests/check.nu: on the graphics card where there is
# one, on the CPU backend where there is a C++ compiler, and once with the sanitizers.
# Without either it skips. Run from the package dir:  ./tests/fluid3d_test.sh
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t fluid3d.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
$NURL tests/check.nu "$WORK/check" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
# (small launches by the hundred: threads that spin between them only get in each other's way)
export OMP_WAIT_POLICY="${OMP_WAIT_POLICY:-passive}"
"$WORK/check" "$WORK" >"$WORK/out" 2>&1
rc=$?
cat "$WORK/out"
[ $rc -eq 77 ] && exit 0
[ $rc -eq 0 ] || exit 1
if grep -q '^on cuda' "$WORK/out" && command -v "${CXX:-c++}" >/dev/null 2>&1; then
    NURL_GPU=cpu "$WORK/check" "$WORK" >"$WORK/cpu.out" 2>&1 || { cat "$WORK/cpu.out"; echo "FAIL on the CPU backend"; exit 1; }
    echo "ok   the same on the CPU backend"
fi
if NURL_SAN=1 $NURL tests/check.nu "$WORK/san" >/dev/null 2>&1; then
    ASAN_OPTIONS=symbolize=0:protect_shadow_gap=0 "$WORK/san" "$WORK" >"$WORK/san.out" 2>&1 || { tail -30 "$WORK/san.out"; echo "FAIL with the sanitizers"; exit 1; }
    echo "ok   the same with the sanitizers"
fi
