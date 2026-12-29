#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  compiler/tests/lib_safe_fn.sh — a standard-library function with no
#  raw memory in it is safe code (AGORA-1114).
#
#  The library's trusted base is its raw code (docs/MEMORY.md §6.4). A
#  file of the library tree may use raw memory without `unsafe`, but only
#  a function that does is trusted for it: one whose signature and body
#  hold no raw construct is checked as a program's function is. Before,
#  every function of a library file was trusted, and a safe one that
#  handed back a view of a value it released compiled clean and read
#  freed memory in its caller.
#
#  A copy of the library gets one more file, holding:
#    - that function (`view`, the AGORA-1114 repro): refused, with the
#      diagnostic a program gets;
#    - a raw function (a pointer cast, no `unsafe`): still trusted;
#    - a safe function that is right: compiles.
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
[ -x "$NURLC" ] || { echo "lib_safe_fn: $NURLC not found — run ./build.sh" >&2; exit 2; }
NURLC="$(cd "$(dirname "$NURLC")" && pwd)/$(basename "$NURLC")"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
note() { printf '  %-64s %s\n' "$1" "$2"; }
ok() { note "$1" "ok"; }
bad() { note "$1" "FAIL — $2"; fails=$((fails + 1)); }

# The library root: a copy of the library's sources (the trusted tree is
# the one $NURL_STDLIB selects, by canonical path, so a symlink into the
# checkout would be the checkout's tree, not this one).
L="$WORK/lib"
(cd "$ROOT" && find stdlib -name '*.nu' -print0 | while IFS= read -r -d '' f; do
    mkdir -p "$L/$(dirname "$f")" && cp "$f" "$L/$f"
done)

cat > "$L/stdlib/ext/zz_lib_safe_fn.nu" <<'EOF'
$ `stdlib/ext/json.nu`

// A safe function of the library: `field` hands back a copy of its own, and
// `view` a view of that, released on return.
@ first Json r → ?Json {
    ?? ( json_obj_get r `c` ) { T cs → { ^ ( json_arr_get cs 0 ) } F → {} }
    ^ @ ?Json { F }
}
@ field Json r s f → ?Json {
    ?? ( first r ) {
        T ch → { ?? ( json_obj_get ch `m` ) { T m → { ^ ( mem_dup ( json_obj_get m f ) ) } F → {} } }
        F → {}
    }
    ^ @ ?Json { F }
}
@ view Json r s f → s {
    ?? ( field r f ) { T v → { ^ ( json_str_data v ) } F → {} }
    ^ ``
}
EOF

cat > "$L/stdlib/ext/zz_lib_raw_fn.nu" <<'EOF'
$ `stdlib/core/vec.nu`

// A raw function of the library: trusted, as the library's raw code is.
@ zz_peek_first ( Vec i ) xs → i {
    ? == 0 ( vec_len [i] xs ) { ^ 0 } {}
    : *i p ( vec_data [i] xs )
    ^ . p 0
}

// A safe one that is right: what it hands back it owns.
@ zz_sum ( Vec i ) xs → i {
    : ~ i s 0
    ~ x xs { = s + s x }
    ^ s
}
EOF

# Raw reads the scan must see (CodeRabbit on github#2632): a pointer field
# named with a capital, read through a chain and out of a
# block; each function compiles only if it is taken for raw (trusted).
cat > "$L/stdlib/ext/zz_lib_raw_reads.nu" <<'EOF'
: ZZBox [A] { * A Ptr i n }

@ zz_box_first ( ZZBox i ) b → i { ^ . . b Ptr 0 }
@ zz_block_first ( ZZBox i ) b → i { ^ . . { b } Ptr 0 }
@ zz_clo_ptr → i {
    : ?*( @ i ) p @ ?*( @ i ) { F }
    ? . p 0 { : ( @ i ) f . . p 1 0 } {}
    ^ 0
}
EOF

# A narrowing cast to `u` (and `u8`) is no raw construct: safe code.
cat > "$L/stdlib/ext/zz_lib_casts.nu" <<'EOF'
@ zz_low_u i x → u { ^ # u & x 255 }
@ zz_low_u8 i x → u8 { ^ # u8 & x 255 }
EOF

# A `*` written against a value multiplies: spacing alone does not make
# it a pointer type.
cat > "$L/stdlib/ext/zz_lib_stars.nu" <<'EOF'
@ zz_sq i a → i { ^ *a a }
@ zz_sq_call i a → i { ^ *( zz_sq a ) a }
EOF

# A field read of a name declared with a struct type reads that struct's
# field (AGORA-1312): a plain struct's `pos` is no raw memory although a
# sealed struct (`raw :`) of the library has a field named `pos` too. A
# read of the sealed one's field is still raw.
cat > "$L/stdlib/ext/zz_lib_fieldnames.nu" <<'EOF'
raw : ZZSealed { i pos i n }
: ZZCursor { i pos i n }

@ zz_cur_pos inout ZZCursor c → i { = . c pos + . c pos 1 ^ . c pos }
@ zz_cur_local i k → i {
    : ~ ZZCursor c @ ZZCursor { k 0 }
    = . c pos + . c pos 1
    ^ . c pos
}
@ zz_sealed_pos ZZSealed z → i { ^ . z pos }

// A name bound again, by a payload, to a generic handle of the library:
// its field `Ptr` is raw memory, though a plain struct's `Ptr` is not. The
// rebinding takes back what the parameter's type said, so the function is
// raw (trusted) and compiles, as its twin with a fresh name does.
: ZZPlain { i Ptr }
: ZZHold [A] { * A Ptr i n }
@ zz_shadowed ZZPlain c ?( ZZHold i ) o → i {
    ?? o { T c → { ^ # i . c Ptr } F → {} }
    ^ . c Ptr
}
@ zz_fresh ZZPlain c ?( ZZHold i ) o → i {
    ?? o { T h → { ^ # i . h Ptr } F → {} }
    ^ . c Ptr
}

// The same for a name that is a type's word, `v`, `s`, `i`.
@ zz_cur_word ZZCursor v → i { ^ . v pos }
@ zz_cur_word_local i k → i {
    : ZZCursor s @ ZZCursor { k 0 }
    ^ . s pos
}
@ zz_word_shadowed ZZPlain v ?( ZZHold i ) o → i {
    ?? o { T v → { ^ # i . v Ptr } F → {} }
    ^ . v Ptr
}
EOF

# A primitive that takes and answers numbers or vector registers is
# arithmetic: a library function that calls it is as safe as one that adds
# (AGORA-2000). One that reads or writes memory is not.
cat > "$L/stdlib/ext/zz_lib_numprim.nu" <<'EOF'
@ zz_num_bits u64 x → i { ^ + # i ( nurl_ctz x ) # i ( nurl_popcnt x ) }
@ zz_num_vec v128 a v128 b → u64 { ^ ( nurl_v128_eqmask8 ( nurl_v128_add8 a b ) ( nurl_v128_zero ) ) }
@ zz_num_wide v256 a → u64 { ^ ( nurl_v256_sltmask8 a ( nurl_v256_bcast8 32 ) ) }
@ __zz_num_helper v128 a → u64 { ^ ( nurl_v128_sltmask8 a ( nurl_v128_zero ) ) }
@ zz_num_calls v128 a → u64 { ^ ( __zz_num_helper a ) }
@ zz_mem_load s p → u64 { ^ ( nurl_v128_get64 ( nurl_v128_ld # *u p ) 0 ) }
@ zz_mem_ctl s p → v { ( nurl_vctl_set p 1 0 ) }
@ zz_mem_print i x → v { ( nurl_print_int x ) }
EOF

cat > "$WORK/bad.nu" <<'EOF'
$ `stdlib/ext/zz_lib_safe_fn.nu`
@ main → i {
    ?? ( json_parse `{"c":[{"m":{"t":"hello there"}}]}` ) {
        T r → { ( nurl_print ( view r `t` ) ) ( nurl_print `\n` ) }
        F _ → {}
    }
    ^ 0
}
EOF

cat > "$WORK/good.nu" <<'EOF'
$ `stdlib/core/vec.nu`
$ `stdlib/ext/zz_lib_raw_fn.nu`
@ main → i {
    : ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 4 ) ( vec_push [i] xs 5 )
    ( nurl_println_int + ( zz_peek_first xs ) ( zz_sum xs ) )
    ^ 0
}
EOF

T="a safe library function returning a view of a released value"
(cd "$WORK" && NURL_STDLIB="$L" "$NURLC" bad.nu) > /dev/null 2> "$WORK/bad.err"
rc=$?
if [ $rc -eq 0 ]; then
    bad "$T" "accepted"
elif grep -q "zz_lib_safe_fn.nu:17:.*the returned value views a value that is released before it leaves" "$WORK/bad.err"; then
    ok "$T"
else
    bad "$T" "refused, but not by the return-view rule at line 17: $(head -c 400 "$WORK/bad.err")"
fi

T="a raw library function is trusted; a right safe one compiles"
if (cd "$WORK" && NURL_STDLIB="$L" "$NURLC" --no-dce good.nu) > /dev/null 2> "$WORK/good.err"; then
    ok "$T"
else
    bad "$T" "refused: $(head -c 400 "$WORK/good.err")"
fi

T="the library file itself, every function compiled (--no-dce)"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce stdlib/ext/zz_lib_raw_fn.nu) > /dev/null 2> "$WORK/lib.err"; then
    ok "$T"
else
    bad "$T" "refused: $(head -c 400 "$WORK/lib.err")"
fi

T="raw reads behind a capital field name, out of a block and through a closure pointer"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce stdlib/ext/zz_lib_raw_reads.nu) > /dev/null 2> "$WORK/reads.err"; then
    ok "$T"
else
    bad "$T" "refused: $(head -c 400 "$WORK/reads.err")"
fi

# (core IR `fn` header: field 7 the flags, bit 0 the body's raw memory)
T="a cast to u or u8 leaves a library function safe (flag bit 0 clear)"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce --emit-core stdlib/ext/zz_lib_casts.nu) > "$WORK/casts.core" 2> "$WORK/casts.err" \
    && [ "$(awk -F'\t' '$1 == "fn" && ($2 == "zz_low_u" || $2 == "zz_low_u8") && $7 % 2 == 0' "$WORK/casts.core" | wc -l)" -eq 2 ]; then
    ok "$T"
else
    bad "$T" "$(grep '^fn.zz_low' "$WORK/casts.core" | tr '\n' ' ') $(head -c 300 "$WORK/casts.err")"
fi

T="a \`*\` against a value leaves a library function safe (flag bit 0 clear)"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce --emit-core stdlib/ext/zz_lib_stars.nu) > "$WORK/stars.core" 2> "$WORK/stars.err" \
    && [ "$(awk -F'\t' '$1 == "fn" && ($2 == "zz_sq" || $2 == "zz_sq_call") && $7 % 2 == 0' "$WORK/stars.core" | wc -l)" -eq 2 ]; then
    ok "$T"
else
    bad "$T" "$(grep '^fn.zz_sq' "$WORK/stars.core" | tr '\n' ' ') $(head -c 300 "$WORK/stars.err")"
fi

T="a plain struct's field shares a sealed struct's name: safe; the sealed one's, or a rebound name's: raw"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce --emit-core stdlib/ext/zz_lib_fieldnames.nu) > "$WORK/fields.core" 2> "$WORK/fields.err" \
    && [ "$(awk -F'\t' '$1 == "fn" && ($2 == "zz_cur_pos" || $2 == "zz_cur_local" || $2 == "zz_cur_word" || $2 == "zz_cur_word_local") && $7 % 2 == 0' "$WORK/fields.core" | wc -l)" -eq 4 ] \
    && [ "$(awk -F'\t' '$1 == "fn" && ($2 == "zz_sealed_pos" || $2 == "zz_shadowed" || $2 == "zz_fresh" || $2 == "zz_word_shadowed") && $7 % 2 == 1' "$WORK/fields.core" | wc -l)" -eq 4 ]; then
    ok "$T"
else
    bad "$T" "$(grep '^fn.zz_' "$WORK/fields.core" | tr '\n' ' ') $(head -c 300 "$WORK/fields.err")"
fi

T="a call of a primitive over numbers and registers is safe; of one over memory raw"
if (cd "$L" && NURL_STDLIB="$L" "$NURLC" --no-dce --emit-core stdlib/ext/zz_lib_numprim.nu) > "$WORK/num.core" 2> "$WORK/num.err" \
    && [ "$(awk -F'\t' '$1 == "fn" && $2 ~ /^(__)?zz_num_/ && $7 % 2 == 0' "$WORK/num.core" | wc -l)" -eq 5 ] \
    && [ "$(awk -F'\t' '$1 == "fn" && $2 ~ /^zz_mem_/ && $7 % 2 == 1' "$WORK/num.core" | wc -l)" -eq 3 ]; then
    ok "$T"
else
    bad "$T" "$(grep '^fn.*zz_' "$WORK/num.core" | tr '\n' ' ') $(head -c 300 "$WORK/num.err")"
fi

if [ $fails -ne 0 ]; then
    echo "lib_safe_fn: $fails assertion(s) failed"
    exit 1
fi
echo "lib_safe_fn: all assertions hold"
