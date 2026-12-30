#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/mask_low_bits_ir.sh — a constant mask leaves out the low bits
#  that what it masks never has (__mask_lower, AGORA-2060).
#
#  `= g & + g 16 63` with g a multiple of 16 is emitted with 48: LLVM does not
#  find out what g is, and keeps an addition and a mask for every `& + g lane 63`
#  in the loop (hash_join ran 11 % more instructions for it).
#
#  Each function below either has its masks narrowed to the number that stands
#  behind it, or keeps them, since something it does can set the bit: an odd
#  start, an odd step on one way, another variable's value, an address handed
#  on. That narrowed masks change no result is for tools/fuzz/genprog.py
#  (`mask_walk`), and tests/mask_low_bits.nu runs these.
#
#  Exit 0 iff every mask is the one expected.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
# (A relative override names a path from where the script was started.)
case "$NURLC" in /*) ;; */*) NURLC="$PWD/$NURLC" ;; esac
[ -x "$NURLC" ] || { echo "mask_low_bits_ir: $NURLC not found — run ./build.sh" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-34s %s\n' "$1" "$2"; }

(cd "$ROOT" && NURL_STDLIB="$ROOT" "$NURLC" compiler/tests/mask_low_bits.nu) > "$WORK/m.ll" 2> "$WORK/err" || {
    echo "mask_low_bits_ir: the program does not compile"; head -5 "$WORK/err"; exit 1
}
# The masks of a function, in order: `// masks: 48 63` stands above it.
while read -r fn want; do
    got="$(awk -v f="@__nurl_fn.$fn(" '/^define /{on = index($0, f)} on && / = and i(8|16|32|64) /{sub(/.*, /, ""); printf "%s%s", sep, $0; sep = " "}' "$WORK/m.ll")"
    if [ "$got" = "$want" ]; then note "$fn" "ok ($got)"
    else note "$fn" "FAIL — masks $got, expected $want"; fails=$((fails + 1)); fi
done < <(awk '/^\/\/ masks: /{sub(/^\/\/ masks: /, ""); m = $0} /^@ /{if (m != "") print $2, m; m = ""}' "$ROOT/compiler/tests/mask_low_bits.nu")

[ "$fails" = 0 ] || { echo "mask_low_bits_ir: $fails failure(s)"; exit 1; }
echo "mask_low_bits_ir: ok"
