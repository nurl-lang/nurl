#!/usr/bin/env bash
# packages/nproxy/tests/cache_cost.sh — what a change to a URL (a POST's, PUT's or
# DELETE's) costs in a cache zone with n responses, and in one with 16 n, in
# instructions: no clock, and the same on every run. The zone is locked meanwhile,
# so it must not depend on what else is stored. Also runs cache_model.nu.
#
#   packages/nproxy/tests/cache_cost.sh        from the repository root
#
# The counts need valgrind.
set -euo pipefail
PKG="$(cd "$(dirname "$0")/.." && pwd)"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
build() { "$PKG/tests/build.sh" "$W" "tests/$1.nu" "$W/$1" > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; echo "FAIL build $1"; exit 1; }; }

build cache_model
mkdir "$W/tier"
"$W/cache_model" "$W/tier" 20000

command -v valgrind > /dev/null 2>&1 || { echo "cache cost: needs valgrind, not counted"; exit 0; }
build cache_cost
count() { # (nothing where the program fails)
    valgrind --error-exitcode=9 --tool=callgrind --callgrind-out-file=/dev/null "$W/cache_cost" "$@" 2> "$W/count" > /dev/null || { cat "$W/count" >&2; return 1; }
    sed -n 's/.*Collected : *//p' "$W/count"
}
change() { # RESPONSES: instructions a change takes
    local none some
    none=$(count "$1" 0) && some=$(count "$1" 200) && [ -n "$none" ] && [ -n "$some" ] || { echo "FAIL no count with $1 responses" >&2; return 1; }
    echo $(((some - none) / 200))
}
few=$(change 1000) || exit 1
many=$(change 16000) || exit 1
if [ "$many" -gt $((few * 3 / 2)) ]; then
    echo "FAIL a change takes $few instructions with 1000 responses stored, $many with 16000"; exit 1
fi
echo "ok a change takes $few instructions with 1000 responses stored, $many with 16000"
