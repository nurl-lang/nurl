#!/usr/bin/env bash
# ============================================================
#  compiler/tests/codec_safe_fn.sh — the msgpack codec and the JSON
#  float path are safe code: no raw memory in their bodies (AGORA-1369,
#  part 1: msgpack codec + float path; the JSON string-emission
#  cascade follows in the part-2 PR with its scan primitive).
#
#  A library function whose signature and body hold no raw construct is
#  checked as a program's function is (AGORA-1114); the core IR's `fn`
#  line carries that answer in field 7, bit 0 (docs/dev/CORE_IR.md §2).
#  This script compiles the real stdlib/ext/json.nu and msgpack.nu with
#  --no-dce --emit-core and asserts bit 0 clear for every msgpack
#  function, the JSON float path, and the functions that were already
#  safe — not one function: a codec turns safe only together (a raw
#  `__` helper makes each caller raw through __priv_helper_safe). It
#  also guards the reader: the __jp_* parser stays safe and
#  json_parse_n keeps its raw pointer entry (out of scope here).
#
#  Exit 0 iff every assertion holds.
# ============================================================
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
NURLC="${NURLC:-$ROOT/build/nurlc}"
[ -x "$NURLC" ] || { echo "codec_safe_fn: $NURLC not found — run ./build.sh" >&2; exit 2; }
# Resolve to an absolute path before the cd below, so a relative override
# keeps meaning what it meant at the caller's directory. Physical
# semantics (-P) agree with the kernel's own symlink resolution, which
# the -x check above uses, and CDPATH= keeps cd from printing a
# CDPATH-found directory into this substitution.
NURLC="$(CDPATH= cd -P "$(dirname "$NURLC")" && pwd -P)/$(basename "$NURLC")"
export NURL_STDLIB="$ROOT"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fails=0
ok() { printf '  %-72s %s\n' "$1" "ok"; }
bad() { printf '  %-72s %s\n' "$1" "FAIL — $2"; fails=$((fails + 1)); }

cd "$ROOT" || exit 2
if ! "$NURLC" --no-dce --emit-core stdlib/ext/json.nu > "$WORK/json.core" 2> "$WORK/json.err"; then
    echo "codec_safe_fn: stdlib/ext/json.nu refused: $(head -c 400 "$WORK/json.err")" >&2
    exit 1
fi
if ! "$NURLC" --no-dce --emit-core stdlib/ext/msgpack.nu > "$WORK/msgpack.core" 2> "$WORK/msgpack.err"; then
    echo "codec_safe_fn: stdlib/ext/msgpack.nu refused: $(head -c 400 "$WORK/msgpack.err")" >&2
    exit 1
fi

# flag_of FILE NAME — field 7 of NAME's `fn` line; a file-private `__x`
# may appear mangled as `__x__fpN`.
flag_of() {
    awk -F'\t' -v n="$2" '$1=="fn" && ($2==n || index($2, n "__fp")==1) { print $7; exit }' "$1"
}

# check_safe FILE LABEL NAMES... — bit 0 clear for each
check_safe() {
    local f="$1" label="$2" name fl
    shift 2
    for name in "$@"; do
        fl=$(flag_of "$f" "$name")
        if [ -z "$fl" ]; then
            bad "$label/$name" "no fn line in the core IR"
        elif [ $((fl % 2)) -ne 0 ]; then
            bad "$label/$name" "flags=$fl (bit 0 set: raw body)"
        else
            ok "$label/$name flags=$fl"
        fi
    done
}

J="$WORK/json.core"
M="$WORK/msgpack.core"

# The JSON float path (this PR) plus the writer functions that were
# already safe before it. The string-emission cascade (__json_str,
# __json_emit, json_stringify, json_write, json_pretty, jw_key, jw_str,
# jw_string, jw_str_slice, jw_json) is asserted in the part-2 PR that
# rewrites __json_str.
check_safe "$J" "json-float" \
    json_float __json_float_digits jw_float

check_safe "$J" "writer-already-safe" \
    __json_indent json_writer __jw_top __jw_slot __jw_value \
    jw_obj jw_arr jw_end jw_int jw_bool jw_null jw_raw jw_raw_slice jw_ok

check_safe "$J" "reader-guard" \
    json_parse_slice json_parse json_parse_bytes \
    __jp_eof __jp_byte_at __jp_peek __jp_token __jp_match_kw __jp_fail \
    __jp_err_at __jp_number __jp_hex_digit __jp_push_utf8 __jp_read_hex4 \
    __jp_no_string __jp_string __jp_value __jp_scalar __jp_array __jp_object \
    __jp_parse_root \
    json_obj_get json_obj_set json_obj_each json_obj_keys

check_safe "$M" "msgpack" \
    msgpack_err_name msgpack_encode msgpack_decode \
    __mp_enc __mp_enc_elems __mp_enc_str __mp_enc_num __mp_num_is_int \
    __mp_enc_f64_str __mp_enc_f64 __mp_enc_int __mp_enc_arr_header __mp_enc_map_header \
    __md_remaining __md_u8 __md_read_len __md_value __md_classify_bad \
    __md_read_uint __md_read_int __md_read_f32 __md_read_f64 __md_read_str \
    __md_read_str_n __md_read_arr __md_read_arr_n __md_read_map __md_read_map_n

# json_parse_n keeps its raw pointer entry (AGORA-1369 scope: the reader
# work left it raw on purpose); it must not have become safe by accident.
fl=$(flag_of "$J" json_parse_n)
if [ -z "$fl" ]; then bad "json_parse_n" "no fn line";
elif [ $((fl % 2)) -eq 0 ]; then bad "json_parse_n" "flags=$fl — expected its raw entry to remain (bit 0 set)";
else ok "json_parse_n stays raw flags=$fl"; fi

if [ $fails -ne 0 ]; then
    echo "codec_safe_fn: $fails assertion(s) failed"
    exit 1
fi
echo "codec_safe_fn: all assertions hold"
