#!/usr/bin/env bash
# pkg_roots.sh: a root of its own for every package of the tree. Sourced, from the
# checkout's root, by packages/nurl-cert/tests/coverage.sh and tools/ncore/tv_tree.sh.
#   pkg_roots DIR      makes DIR/roots/<package directory> and DIR/deps; fails
#                      where a directory, a link or a copy could not be made
#
# A package imports its dependencies as `deps/<name>/…`, which nurlc looks
# up in the working directory: each package is certified from a root of its
# own, as an installed package's, whose `src` is the package's and whose
# `deps/` links every in-tree package under its manifest name
# (tools/tree_sweep.sh links them the same way). A bundle names its files
# relative to that root (src/main.nu, deps/<name>/…), never by a path of
# this machine (AGORA-1032). On Windows a link is a directory junction,
# which needs no privilege.
link_dir() {
    case "$(uname -s)" in
        MINGW*|MSYS*|CYGWIN*) cmd //c mklink //J "$(cygpath -w "$1")" "$(cygpath -w "$2")" > /dev/null ;;
        *) ln -sfn "$2" "$1" ;;
    esac
}
pkg_roots() {
    local OUT="$1" ROOT="$PWD"
    local d="$OUT/deps" pd name f n
    mkdir -p "$d" "$OUT/roots" || return 1
    for pd in packages/*/; do
        pd="${pd%/}"; pd="${pd#packages/}"
        [ -f "packages/$pd/nurl.toml" ] || continue
        name="$(sed -n 's/^name[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "packages/$pd/nurl.toml" | head -1)"
        [ -n "$name" ] && [ ! -e "$d/$name" ] || continue
        link_dir "$d/$name" "$ROOT/packages/$pd" || return 1
    done
    # (a root holds what the package holds, its nurl.toml among them, which
    # `( pkg_version )` reads; directories linked, files copied, and its
    # deps/ the shared one)
    local e b
    for f in packages/*/src/main.nu; do
        n="$(basename "$(dirname "$(dirname "$f")")")"
        mkdir -p "$OUT/roots/$n" || return 1
        for e in "$ROOT/packages/$n"/*; do
            b="$(basename "$e")"
            [ "$b" = deps ] && continue
            [ -e "$OUT/roots/$n/$b" ] && continue
            if [ -d "$e" ]; then link_dir "$OUT/roots/$n/$b" "$e"; else cp "$e" "$OUT/roots/$n/$b"; fi || return 1
        done
        [ -e "$OUT/roots/$n/deps" ] || link_dir "$OUT/roots/$n/deps" "$d" || return 1
    done
}
