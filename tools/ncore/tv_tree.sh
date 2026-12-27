#!/usr/bin/env bash
# tv_tree.sh: the drop validation (`nurl-cert tv --journal`, tv.sh) over every
# program of the tree nurlc accepts - the hole probes, the compiler's tests,
# the certify corpus, examples/, packages/ - each mismatch named (AGORA-1637). There is
# none: `certify` stops with "LLVM drop validation failed" at one, so a
# mismatch is either a wrong drop insertion in nurlc or a right one the
# validator must read, or say it does not (`unsupported`).
#   tools/ncore/tv_tree.sh [FILE.nu ...]      (default: the whole tree)
# Env: NURLC, NURL_CERT, JOBS (default nproc). Exit 1 on a mismatch, or a
# program the validator gives no answer for.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; cd "$ROOT" || exit 1
export NURLC="${NURLC:-$ROOT/build/nurlc}" NURL_CERT="${NURL_CERT:-$ROOT/build/nurl-cert}" NURL_STDLIB="${NURL_STDLIB:-$ROOT}"
TMP="$(mktemp -d)"; trap 'rm -rf "${TMP:?}"' EXIT
# (A package imports `deps/…`: compiled in a root of its own, as an installed one is.)
. "$ROOT/tools/pkg_roots.sh"
export ROOT TMP
one() {
  src="$1"
  case "$1" in packages/*/src/main.nu) n="${1#packages/}"; cd "$TMP/roots/${n%%/*}" || exit 1; src=src/main.nu ;; esac
  # refused, or no program: nothing to validate. (A package that does not compile
  # here, for a library this host lacks, is said, not passed over: AGORA-1902.)
  "$NURLC" --check "$src" > /dev/null 2>&1 || { case "$1" in packages/*) echo "LEFT OUT $1" ;; esac; exit 0; }
  out="$(timeout 300 bash "$ROOT/tools/ncore/tv.sh" "$src" --journal 2>&1)"
  last="$(printf '%s\n' "$out" | grep -a '^validated ' | tail -1)"
  case "$last" in
    *"mismatch 0"*) echo "ok" ;;
    "") echo "NONE $1: $(printf '%s\n' "$out" | tail -1 | cut -c1-200)" ;;
    *) printf '%s\n' "$out" | grep -a '^mismatch: ' | sed "s|^|BAD $1: |" ;;
  esac
}
export -f one
pkg_roots "$TMP"
if [ $# -gt 0 ]; then printf '%s\n' "$@"; else ls tools/fuzz/holes/*.nu compiler/tests/*.nu tools/ncore/certify/*.nu examples/*.nu packages/*/src/main.nu; fi \
  | xargs -P "${JOBS:-$(nproc)}" -I{} bash -c 'one "$1"' _ {} > "$TMP/out"
grep -v '^ok$' "$TMP/out" | sort
n=$(grep -c '^ok$' "$TMP/out"); bad=$(grep -c '^BAD ' "$TMP/out"); none=$(grep -c '^NONE ' "$TMP/out")
out=$(grep -c '^LEFT OUT ' "$TMP/out")
echo "tv_tree: $n programs with no mismatch, $bad mismatches, $none with no answer, $out packages left out"
[ "$bad" = 0 ] && [ "$none" = 0 ] && [ "$n" -gt 0 ]
