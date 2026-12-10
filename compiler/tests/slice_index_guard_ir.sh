#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/slice_index_guard_ir.sh — a slice element read `. s k`
#  and write `= . s k v` with a runtime index check the index against the
#  slice's length before the access (AGORA-1189):
#    - each access branches on `icmp uge` of the index and the length to
#      a block that calls `nurl_panic_index` (scale reads and writes: two);
#    - the module declares `nurl_panic_index` once, though vec.nu
#      declares it too;
#    - at -O2 a loop bounded by the slice's own length (total, scale)
#      keeps no check, and an index from elsewhere (pick, put_at) keeps
#      its one.
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
CLANG="${CLANG:-clang}"
SRC="$SCRIPT_DIR/slice_index_guard.nu"

[ -x "$NURLC" ] || { echo "slice_index_guard_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-62s %s\n' "$1" "$2"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }
eq() { if [ "$2" = "$3" ]; then note "$1" ok; else bad "$1" "$2, not $3"; fi; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$SRC") > "$WORK/a.ll" 2> "$WORK/a.err" \
    || { echo "slice_index_guard_ir: compiling $SRC failed:"; cat "$WORK/a.err"; exit 1; }

# fn <file> <name>: the body of @__nurl_fn.<name>
fn() {
    awk -v f="@__nurl_fn.$2(" 'index($0, "define ") == 1 && index($0, f) { on = 1 } on { print } on && /^}/ { exit }' "$1"
}
cnt() { grep -cE -- "$2" "$1"; }

for e in total:1 scale:2 pick:1 put_at:1; do
    f="${e%%:*}"
    fn "$WORK/a.ll" "$f" > "$WORK/$f.ll"
    eq "$f: each access compares its index with the length" "$(cnt "$WORK/$f.ll" '= icmp uge i64 ')" "${e#*:}"
    eq "$f: and panics past it" "$(cnt "$WORK/$f.ll" '^  call void @nurl_panic_index\(i64 ')" "${e#*:}"
done
eq "nurl_panic_index is declared once" "$(cnt "$WORK/a.ll" '^declare .*@nurl_panic_index\(')" 1

if [ -z "${OPAQUE_FLAGS+x}" ]; then
    OPAQUE_FLAGS=""
    printf 'declare void @nurl_opaque_probe(i8*, ptr)\n' > "$WORK/probe.ll"
    if ! "$CLANG" -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1 \
        && "$CLANG" -Xclang -opaque-pointers -c "$WORK/probe.ll" -o "$WORK/probe.o" > /dev/null 2>&1; then
        OPAQUE_FLAGS="-Xclang -opaque-pointers"
    fi
fi
# At -O2 the check of an index the loop bounds by the slice's length is
# gone (LLVM proves `k < length`); an index from the caller keeps its own.
# shellcheck disable=SC2086  # (a flag list)
if "$CLANG" -O2 -S -emit-llvm $OPAQUE_FLAGS -Wno-override-module "$WORK/a.ll" -o "$WORK/a.opt.ll" > "$WORK/opt.log" 2>&1; then
    for e in total:0 scale:0 pick:1 put_at:1; do
        fn "$WORK/a.opt.ll" "${e%%:*}" > "$WORK/opt_${e%%:*}.ll"
        eq "${e%%:*} at -O2: ${e#*:} index check(s) left" \
            "$(cnt "$WORK/opt_${e%%:*}.ll" 'call .*@nurl_panic_index\(')" "${e#*:}"
    done
else
    bad "the module optimises at -O2" "$(tail -3 "$WORK/opt.log")"
fi

[ "$fails" -eq 0 ] && { echo "slice_index_guard_ir: all checks hold"; exit 0; }
echo "slice_index_guard_ir: $fails check(s) failed"
exit 1
