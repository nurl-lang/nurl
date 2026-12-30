#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tools/check_idle_unsafe.sh — no `unsafe` in the tree guards nothing.
#
#  nurlc warns about a function marked `unsafe` whose body does nothing that
#  only `unsafe` code may (docs/spec.md §3.3d). A warning stops nobody, and a
#  marker that guards nothing turns the ownership rules off for a whole body.
#  This gate compiles every file with the word in it, with every
#  function in it (--no-dce), and fails on one such warning, or on a file
#  that does not compile, which would tell nothing.
#
#  Without arguments: the tracked sources outside the tests, whose corpus fails
#  on any warning by itself. With arguments: the files under those paths. A
#  package is compiled with this tree's packages for its deps/.
#
#  Usage: tools/check_idle_unsafe.sh [PATH…]
#         NURLC=…   the compiler (default build/nurlc)
#  Exit 0 iff no `unsafe` guards nothing.
# ============================================================
set -u -o pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export NURLC="${NURLC:-$ROOT/build/nurlc}" NURL_STDLIB="$ROOT" ROOT
[ -x "$NURLC" ] || { echo "check_idle_unsafe: $NURLC not found — run ./build.sh" >&2; exit 2; }
cd "$ROOT" || exit 2
ulimit -s unlimited 2> /dev/null || true

if [ $# -eq 0 ]; then set -- .; fi
mapfile -t files < <(git grep -lw unsafe -- "$@" | grep -E '\.nu$' \
    | grep -vE '(^|/)tests/|^tools/fuzz/|^stdlib/|/nurlc_lastgood\.nu$')
[ "${#files[@]}" -gt 0 ] || { echo "check_idle_unsafe: no file that says unsafe under: $*" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export WORK

# Only what nurlc says is asked for and nothing is linked, so a foreign library
# this machine does not have is given: the library is a copy of the tree's own
# with the marks build.sh leaves for those it finds.
LIB="$WORK/lib"
export LIB
mkdir -p "$LIB"
git ls-files -z -- 'stdlib/*.nu' 'stdlib/*.tsv' | tar -cf - --null -T - | tar -xf - -C "$LIB"
for lib in $(git grep -hoE '^(unsafe )?& `[a-z0-9_]+`' -- '*.nu' | grep -oE '[a-z0-9_]+`$' | tr -d '`' | sort -u); do
    [ -e "$LIB/stdlib/runtime.$lib" ] || : > "$LIB/stdlib/runtime.$lib"
done

# The packages, with every one of them in the deps/ of each.
PKG="$WORK/packages"
export PKG
for d in packages/*/; do
    p="$(basename "$d")"
    mkdir -p "$PKG/$p/deps"
    for e in "$d"*; do
        [ "$(basename "$e")" = deps ] || ln -s "$ROOT/$e" "$PKG/$p/"
    done
    for o in packages/*/; do ln -s "../../$(basename "$o")" "$PKG/$p/deps/"; done
done

compile() {
    (cd "$1" && "$NURLC" --no-dce "$2") > /dev/null 2> "$3" && return 0
    grep -q 'no build-time sentinel' "$3" || return 1
    (cd "$1" && NURL_STDLIB="$LIB" "$NURLC" --no-dce "$2") > /dev/null 2> "$3"
}
export -f compile

one() {
    local f="$1" dir="$ROOT" src="$1" in="" out="$WORK/${1//\//_}"
    # A package's imports are relative to its own root.
    case "$f" in packages/*/*)
        in="$(cut -d/ -f1-2 <<< "$f")/"; src="${f#"$in"}"; dir="$PKG/$(cut -d/ -f2 <<< "$f")" ;;
    esac
    # The socket layer calls the network driver a unikernel links beside it.
    if [ "$f" = unikernel/net/sockets.nu ]; then
        src="$WORK/sockets_root.nu"
        printf '$ `unikernel/net/netdev_none.nu`\n$ `unikernel/net/sockets.nu`\n@ main → i { ^ 0 }\n' > "$src"
    fi
    if ! compile "$dir" "$src" "$out.err"; then
        echo "$f does not compile:"; head -5 "$out.err"; return
    fi
    grep "warning: 'unsafe' guards nothing" "$out.err" | sed "s#^#$in#"
}
export -f one
printf '%s\n' "${files[@]}" | xargs -P "$(nproc 2> /dev/null || echo 4)" -I{} bash -c 'one "$1"' _ {} | sort -u > "$WORK/found"

if [ -s "$WORK/found" ]; then
    cat "$WORK/found"
    echo "check_idle_unsafe: FAILED — remove the 'unsafe' named above; the body is then checked like the rest of the program." >&2
    exit 1
fi
echo "check_idle_unsafe: no 'unsafe' guards nothing (${#files[@]} files)"
