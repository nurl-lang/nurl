#!/usr/bin/env bash
# tv_tree.sh: the drop validation (`nurl-cert tv --journal`, tv.sh) over every
# program of the tree nurlc accepts - the hole probes, the compiler's tests,
# the certify corpus, examples/, packages/ - each mismatch named (AGORA-1637). There is
# none: `certify` stops with "LLVM drop validation failed" at one, so a
# mismatch is either a wrong drop insertion in nurlc or a right one the
# validator must read, or say it does not (`unsupported`).
#   tools/ncore/tv_tree.sh [FILE.nu ...]      (default: the whole tree)
# Env: NURLC, NURL_CERT, JOBS (default nproc). Exit 1 on a mismatch, a
# program the validator gives no answer for, or one that was never asked about.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT" || exit 1
export NURLC="${NURLC:-$ROOT/build/nurlc}" NURL_CERT="${NURL_CERT:-$ROOT/build/nurl-cert}" NURL_STDLIB="${NURL_STDLIB:-$ROOT}"
# (a program is compiled in a directory of its own: a path given is made whole,
# and a command's name is looked up here, from the root)
whole() {
  local p="$1"
  case "$p" in */*) ;; *) p="$(type -P -- "$p")" || { echo "tv_tree: no command $1" >&2; return 1; } ;; esac
  case "$p" in /*|[A-Za-z]:*) ;; *) p="$ROOT/$p" ;; esac
  [ -x "$p" ] || { echo "tv_tree: no program $p" >&2; return 1; }
  echo "$p"
}
NURLC="$(whole "$NURLC")" && NURL_CERT="$(whole "$NURL_CERT")" && NURL_STDLIB="$(cd "$NURL_STDLIB" && pwd)" || exit 1
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP:?}"' EXIT
# (A package imports `deps/…`: compiled in a root of its own, as an installed one is.)
. "$ROOT/tools/pkg_roots.sh"
# (…and where the caller confines what a compilation may read, the directories are
# made whole too, and those roots may be read)
if [ -n "${NURL_IMPORT_ROOTS:-}" ]; then
  IFS=: read -r -a may <<< "$NURL_IMPORT_ROOTS"; NURL_IMPORT_ROOTS="$TMP/roots"
  for d in "${may[@]}"; do
    [ -n "$d" ] || continue
    d="$(cd -- "$d" 2> /dev/null && pwd)" || { echo "tv_tree: NURL_IMPORT_ROOTS names a directory that is not there" >&2; exit 1; }
    NURL_IMPORT_ROOTS="$NURL_IMPORT_ROOTS:$d"
  done
  export NURL_IMPORT_ROOTS
fi
export ROOT TMP
one() {
  answer "$1" && echo "asked $1"
}
# (a package's own program: `*` alone would take packages/x/y/src/main.nu for x's)
entry() { case "$1" in packages/*/*/src/main.nu) return 1 ;; packages/*/src/main.nu) return 0 ;; *) return 1 ;; esac; }
answer() (
  src="$1"
  [ -f "$1" ] || { echo "NONE $1: no such file"; exit; }
  entry "$1" && { n="${1#packages/}"; cd "$TMP/roots/${n%%/*}" 2> /dev/null || { echo "NONE $1: the package has no root of its own to be compiled in"; exit; }; src=src/main.nu; }
  # refused, or no program: nothing to validate. (A package that does not compile
  # here, for a library this host lacks, is said, not passed over: AGORA-1902.)
  "$NURLC" --check "$src" > /dev/null 2>&1 || { case "$1" in packages/*) echo "LEFT OUT $1" ;; *) echo refused ;; esac; exit 0; }
  out="$(timeout 300 bash "$ROOT/tools/ncore/tv.sh" "$src" --journal 2>&1)"
  last="$(printf '%s\n' "$out" | grep -a '^validated ' | tail -1)"
  case "$last" in
    *"mismatch 0"*) echo "ok" ;;
    "") echo "NONE $1: $(printf '%s\n' "$out" | tail -1 | cut -c1-200)" ;;
    *) printf '%s\n' "$out" | grep -a '^mismatch: ' | sed "s|^|BAD $1: |" ;;
  esac
)
export -f one entry answer
# (a program given is named by its path from the root, `packages/a/../b/…` is b's. Its
# directory is the one the system opens, links followed; a file that is a link stays
# one: what it imports is looked for beside it)
named() {
  local f d
  for f in "$@"; do
    d="$(realpath -m --relative-base="$ROOT" -- "$(dirname -- "$f")")"; f="${f##*/}"
    [ "$d" = . ] && echo "$f" || echo "$d/$f"
  done
}
if [ $# -gt 0 ]; then named "$@"; else ls tools/fuzz/holes/*.nu compiler/tests/*.nu tools/ncore/certify/*.nu examples/*.nu packages/*/src/main.nu; fi > "$TMP/in"
# (the packages' roots, where a program asked for is a package's)
while IFS= read -r f; do entry "$f" && { pkg_roots "$TMP" || { echo "tv_tree: the packages' roots could not be made"; exit 1; }; break; }; done < "$TMP/in"
xargs -d '\n' -P "${JOBS:-$(nproc)}" -I{} bash -c 'one "$1"' _ {} < "$TMP/in" > "$TMP/out"
# (one whose worker did not come to its end)
sed -n 's/^asked //p' "$TMP/out" | sort > "$TMP/asked"
sort "$TMP/in" | comm -23 - "$TMP/asked" | sed 's/$/: its run did not end/; s/^/NONE /' >> "$TMP/out"
grep -v '^ok$\|^refused$\|^asked ' "$TMP/out" | sort
n=$(grep -c '^ok$' "$TMP/out"); bad=$(grep -c '^BAD ' "$TMP/out"); none=$(grep -c '^NONE ' "$TMP/out")
out=$(grep -c '^LEFT OUT ' "$TMP/out"); refused=$(grep -c '^refused$' "$TMP/out")
echo "tv_tree: $n programs with no mismatch, $bad mismatches, $none with no answer, $out packages left out; nurlc refuses $refused"
[ "$bad" = 0 ] && [ "$none" = 0 ] && [ "$n" -gt 0 ]
