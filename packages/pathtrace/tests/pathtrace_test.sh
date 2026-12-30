#!/bin/sh
# packages/pathtrace — energy (tests/furnace.nu) and pictures (tests/scenes.nu) on the
# graphics card and on the CPU backend. A device that is not there is skipped.
# Run from the package dir:  ./tests/pathtrace_test.sh
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"
if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi
WORK="$(mktemp -d -t pathtrace.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p deps
# (what a dependency needs stands beside it, as nurlpkg installs it)
link() { for d in $(sed -n 's/^\([a-z0-9_-]*\) = { path = .*/\1/p' "$1/nurl.toml"); do [ -e "deps/$d" ] || ln -s "../../$d" "deps/$d"; [ -n "${seen##* $d *}" ] && { seen="$seen$d "; link "../$d"; }; done; }
seen=" "
link .
fail=0
for t in furnace scenes; do
    $NURL "tests/$t.nu" "$WORK/$t" >/dev/null 2>"$WORK/err" || { cat "$WORK/err"; exit 1; }
    for b in cuda cpu; do
        NURL_GPU=$b "$WORK/$t" $b >"$WORK/out" 2>"$WORK/log"; rc=$?
        if grep -q '^no device' "$WORK/out"; then echo "skip $t on $b"; continue; fi
        grep -E '^(ok|FAIL)' "$WORK/out" | sed "s/^/$b: /"
        [ $rc -eq 0 ] || { fail=1; tail -5 "$WORK/log"; }
    done
done
[ $fail -eq 0 ] && echo "pathtrace: all passed" || echo "pathtrace: FAILURES"
exit $fail
