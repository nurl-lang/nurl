#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/carry_chain_ir.sh — the two halves of a sum with a carry share
#  one sum (AGORA-1725).
#
#  nurl_addc_lo and nurl_addc_hi are wrappers of one core. When each had a sum of
#  its own, LLVM simplified the one in _hi before it put the two together: the
#  carry out of `sum + c` became `~sum < c`, a comparison of another number, and
#  no later pass found that both add the same. x25519 took 4 % more instructions
#  for it on WebAssembly, poly1305 4.5 %.
#
#  Here four words are added with their carries, and optimised: seven additions
#  (the first carry in is 0), and no number turned round.
#
#  Exit 0 iff both hold.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (A relative override names a path from where the script was started.)
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
[ -x "$NURLC" ] || { echo "carry_chain_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }
CLANG="${CLANG:-clang}"
command -v "$CLANG" >/dev/null 2>&1 || { echo "carry_chain_ir: needs clang, skipped"; exit 0; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/add4.nu" <<'NU'
$ `stdlib/core/io.nu`

@ add4 u64 a0 u64 a1 u64 a2 u64 a3 u64 b0 u64 b1 u64 b2 u64 b3 → u64 {
    : u64 r0 ( nurl_addc_lo a0 b0 # u64 0 )
    : u64 c0 ( nurl_addc_hi a0 b0 # u64 0 )
    : u64 r1 ( nurl_addc_lo a1 b1 c0 )
    : u64 c1 ( nurl_addc_hi a1 b1 c0 )
    : u64 r2 ( nurl_addc_lo a2 b2 c1 )
    : u64 c2 ( nurl_addc_hi a2 b2 c1 )
    : u64 r3 ( nurl_addc_lo a3 b3 c2 )
    : u64 c3 ( nurl_addc_hi a3 b3 c2 )
    ^ ^^ ^^ r0 r1 ^^ r2 ^^ r3 c3
}

@ main → i { ( nurl_println_int # i ( add4 # u64 -1 # u64 -1 # u64 3 # u64 4 # u64 1 # u64 0 # u64 7 # u64 -5 ) ) ^ 0 }
NU
(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" "$WORK/add4.nu") > "$WORK/a.ll" 2> "$WORK/err" || {
    echo "carry_chain_ir: the program does not compile"; head -5 "$WORK/err"; exit 1
}
"$CLANG" -O2 -S -emit-llvm -Wno-override-module "$WORK/a.ll" -o "$WORK/o.ll" 2> "$WORK/err" || {
    echo "carry_chain_ir: clang refuses it"; head -5 "$WORK/err"; exit 1
}
awk '/^define .*add4\(/{on = 1} on{print} on && /^}/{exit}' "$WORK/o.ll" > "$WORK/f"
[ -s "$WORK/f" ] || { echo "carry_chain_ir: FAIL — no add4 in what clang made"; exit 1; }
adds="$(grep -c ' = add ' "$WORK/f")"
turned="$(grep -c ' = xor i64 .*, -1$' "$WORK/f")"
if [ "$adds" -gt 7 ] || [ "$turned" -gt 0 ]; then
    echo "carry_chain_ir: FAIL — $adds additions for 7, $turned numbers turned round for 0"; exit 1
fi
echo "carry_chain_ir: ok ($adds additions)"
