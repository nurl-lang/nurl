#!/bin/sh
# tests/safety.sh — machine-enforced safety guardrails.
#
# 1. ZERO `unsafe` declarations in src/ and tests/ — the standing hard
#    rule (previously verified by hand with a grep; automated here, same
#    semantics: no `unsafe @`, `unsafe %`, `unsafe &` declarations).
#
# 2. FFI ALLOWLIST — machine-enforced. src/ may call only allowlisted
#    stdlib `& `c`` declarations:
# - nurl_errno_get — the errno allowlist (justification and
#        discipline comments at the allowlist block in src/linux.nu);
#      - nurl_f64_to_bits, nurl_bits_to_f64, nurl_f32_to_bits,
# nurl_bits_to_f32 — the scalar-FP bitcast allowlist
# (justification and discipline comments
#        at the allowlist block in src/interp.nu): FP registers hold
#        raw IEEE-754 bit patterns and NURL's `#` casts between i and
#        f are NUMERIC, so safe NURL has no bit-punning surface —
#        these four stdlib/std/floatbits.nu declarations are the
#        sanctioned bitcast surface (memcpy bitcasts in runtime_core.c,
#        zero-allocation, strict-aliasing-safe, correct for NaN/±Inf/
#        subnormals). FP arithmetic itself is native NURL f/f32
#        (LLVM IEEE-754, correctly rounded — the same host FPU qemu
#        uses); the bitcasts appear only at the register-file/memory
#        boundary.
#      - the pre-existing print/string builtin baseline (nurl_eprintln,
#        nurl_eprint, nurl_println, nurl_str_int) that src/ already
#        called before the allowlist existed.
#    Any other direct call to a stdlib FFI declaration in src/ FAILS
#    this test. New exceptions require editing the allowlist below and
#    the justification block in src/ together, with user approval.
#
# Run from anywhere; exits non-zero on any violation.

set -u
cd "$(dirname "$0")/.."
STDLIB=${NURL_STDLIB:-$HOME/.nurl}/stdlib
fail=0

# The code of a directory without its comments, all white space one space, so
# that it does not matter how it is laid out. What stands in backticks is text,
# over several lines too, and goes as well.
code() {
    find "$1" -name '*.nu' -exec awk '
        FNR == 1 { text = 0 }
        { out = ""
          for (i = 1; i <= length($0); i++) {
              c = substr($0, i, 1)
              if (c == "`") text = !text
              if (!text && substr($0, i, 2) == "//") break
              if (!text) out = out c
          }
          print out }' {} + | tr -s ' \t\r\n' ' '
}

echo "safety: checking zero unsafe declarations..."
# other words may stand between it and the declaration: `unsafe inline @`
if { code src; code tests; } | grep -oE '(^|[^A-Za-z0-9_])unsafe( [a-z]+)* ?[@%&]( [^ ]+)?'; then
    echo "FAIL safety: unsafe declaration found (above)" >&2
    fail=1
else
    echo "PASS safety: zero unsafe declarations"
fi

echo "safety: checking the FFI allowlist..."
# every stdlib `& `c`` declaration name
names=$(grep -rhoE '& `c` @ [A-Za-z0-9_]+' "$STDLIB" 2>/dev/null | awk '{print $4}' | sort -u)
if [ -z "$names" ]; then
    echo "FAIL safety: could not enumerate stdlib FFI declarations (STDLIB=$STDLIB)" >&2
    exit 1
fi

# the allowlist: the errno exception + the scalar-FP bitcast
# exception + the pre-existing baseline
allow=" nurl_errno_get nurl_f64_to_bits nurl_bits_to_f64 nurl_f32_to_bits nurl_bits_to_f32 nurl_eprintln nurl_eprint nurl_println nurl_str_int "

called=$(code src | grep -oE '\( ?[A-Za-z_][A-Za-z0-9_]*' | tr -d '( ' | sort -u)
bad=0
for n in $names; do
    case "$allow" in
        *" $n "*) continue ;;
    esac
    if printf '%s\n' "$called" | grep -qx "$n"; then
        echo "FAIL safety: non-allowlisted FFI call: $n" >&2
        grep -rn "$n" src/ | head -3 >&2
        bad=1
    fi
done
if [ "$bad" = 0 ]; then
    echo "PASS safety: FFI calls in src/ are within the allowlist"
else
    fail=1
fi

if [ "$fail" = 0 ]; then
    echo "safety.sh: ALL PASS"
else
    echo "safety.sh: FAILURES" >&2
fi
exit "$fail"
