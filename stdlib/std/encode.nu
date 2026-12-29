// stdlib/std/encode.nu — hex + base64 encoding (RFC 4648)
//
// All public functions take a raw `s` (NUL-terminated; for an owned
// String use `( string_data str )`) and return either an owned `String`
// or `! String ParseErr`. Decoded output is also a `String` — fine for
// text payloads, but binary data containing NUL bytes will be truncated
// by `string_data`-based consumers (the underlying buffer keeps the full
// length in `string_len`, so manual byte-loops still work).
//
//   ( hex_encode s )           → String              lowercase, 2 chars/byte
//   ( hex_decode s )           → ! String ParseErr   accepts upper/lower
//   ( b64_encode s )           → String              standard alphabet, padded
//   ( b64_encode_len *u i )    → String              binary-safe; raw pointer:
//                                                     `unsafe` callers only
//   ( b64_encode_string String ) → String            binary-safe (NUL ok)
//   ( b64_encode_vec (Vec u) ) → String              binary-safe
//   ( b64_decode s )           → ! String ParseErr   standard, padding optional
//   ( b64_url_encode s )       → String              URL-safe (- _), no padding
//   ( b64_url_decode s )       → ! String ParseErr   URL-safe, padding optional
//   ( b32_encode s )           → String              standard alphabet, padded
//   ( b32_encode_len *u i )    → String              binary-safe; raw pointer:
//                                                     `unsafe` callers only
//   ( b32_encode_vec (Vec u) ) → String              binary-safe
//   ( b32_decode s )           → ! String ParseErr   standard, padding optional,
//                                                     case-insensitive (TOTP)

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/errors.nu`

// ── Hex ────────────────────────────────────────────────────────────

@ __hex_digit i n → i {
    // 0-9 → '0' (48), 10-15 → 'a' (97)
    ? < n 10 { ^ + 48 n } {}
    ^ + 87 n
}

@ hex_encode s str → String {
    : i len ( nurl_str_len str )
    : String out ( string_with_cap * len 2 )
    ? > len 0 {
        : *u src # *u str
        // Exactly 2 output bytes per input byte — reserve once and write
        // through the cursor (string_push_char is ~12x the cost here).
        : *u w ( string_reserve_at out * len 2 )
        : ~ i i 0
        ~ < i len {
            : i b & # i . src i 255
            = . w * i 2 # u ( __hex_digit & 15 / b 16 )
            = . w + * i 2 1 # u ( __hex_digit & b 15 )
            = i + i 1
        }
        ( string_commit out * len 2 )
    } {}
    ^ out
}

// Returns 0..15, or -1 on non-hex byte.
@ __hex_value i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}  // 0-9
    ? & >= c 97 <= c 102 { ^ + 10 - c 97 } {}  // a-f
    ? & >= c 65 <= c 70 { ^ + 10 - c 65 } {}  // A-F
    ^ -1
}

@ hex_decode s str → !String ParseErr {
    : i len ( nurl_str_len str )
    ? == len 0 { ^ @ !String ParseErr { F @ ParseErr { Empty } } } {}
    ? != 0 & len 1 {
        ^ @ !String ParseErr { F @ ParseErr { BadFormat } }
    } {}
    : String out ( string_with_cap / len 2 )
    : ~ i i 0
    ~ < i len {
        : i hi ( __hex_value ( nurl_str_at str len i ) )
        : i lo ( __hex_value ( nurl_str_at str len + i 1 ) )
        ? | < hi 0 < lo 0 {
            ^ @ !String ParseErr { F @ ParseErr { BadFormat } }
        } {}
        ( string_push_char out + lo * hi 16 )
        = i + i 2
    }
    ^ @ !String ParseErr { T out }
}

// ── Base64 (RFC 4648) ───────────────────────────────────────────────

// Encode index n in 0..63 to its alphabet character. `url` selects the
// URL-safe alphabet (`-` and `_` for indices 62 and 63).
@ __b64_digit i n b url → i {
    ? < n 26 { ^ + 65 n } {}  // 'A' + n
    ? < n 52 { ^ + 97 - n 26 } {}  // 'a' + (n-26)
    ? < n 62 { ^ + 48 - n 52 } {}  // '0' + (n-52)
    ? == n 62 {
        ? url { ^ 45 } {}  // '-'
        ^ 43  // '+'
    } {}
    ? url { ^ 95 } {}  // '_'
    ^ 47  // '/'
}

// Twelve bytes into sixteen digits a step, over the front of `d`; how many
// bytes it took. (After Muła and Lemire, "Faster Base64 Encoding and Decoding
// Using AVX2 Instructions", ACM Trans. Web 12(3), 2018.) Each group of three
// bytes a b c is spread to b a c b, where the four fields of six bits lie
// inside one 32-bit lane and three shifts away from a byte each; a digit is
// its field plus an offset that depends on the range it lies in.
simd @ __b64_blocks ( Slice u ) d ( Slice u ) w b url → i {
    : i n ( slice_len [u] d )
    : v128 spread ( nurl_v128_set64 0x0405030401020001 0x0a0b090a07080607 )
    : v128 f0 ( nurl_v128_bcast32 0x0000fc00 )
    : v128 f1 ( nurl_v128_bcast32 0x000003f0 )
    : v128 f2 ( nurl_v128_bcast32 0x0fc00000 )
    : v128 f3 ( nurl_v128_bcast32 0x003f0000 )
    // Entry 0 is for the fields 26 to 51, 1 to 10 for 52 to 61, 11 and 12 for
    // 62 and 63, 13 for 0 to 25.
    : v128 offsets ? url
    ( nurl_v128_set64 0xfcfcfcfcfcfcfc47 0x00004120effcfcfc )
    ( nurl_v128_set64 0xfcfcfcfcfcfcfc47 0x000041f0edfcfcfc )
    : v128 c51 ( nurl_v128_bcast8 51 )
    : v128 c26 ( nurl_v128_bcast8 26 )
    : v128 c13 ( nurl_v128_bcast8 13 )
    : ~ i at 0
    : ~ i o 0
    ~ <= at - n 16 {
        : v128 x ( nurl_v128_shuffle8 ( slice_v128 d at ) spread )
        : v128 hi ( nurl_v128_or ( nurl_v128_shr32 ( nurl_v128_and x f0 ) 10 ) ( nurl_v128_shl32 ( nurl_v128_and x f1 ) 4 ) )
        : v128 lo ( nurl_v128_or ( nurl_v128_shr32 ( nurl_v128_and x f2 ) 6 ) ( nurl_v128_shl32 ( nurl_v128_and x f3 ) 8 ) )
        : v128 fields ( nurl_v128_or hi lo )
        // Below 26: the field is not its own maximum with 26.
        : v128 letters ( nurl_v128_andnot ( nurl_v128_eq8 ( nurl_v128_max8u fields c26 ) fields ) c13 )
        : v128 range ( nurl_v128_or ( nurl_v128_subs8u fields c51 ) letters )
        ( slice_put_v128 w o ( nurl_v128_add8 fields ( nurl_v128_shuffle8 offsets range ) ) )
        = at + at 12
        = o + o 16
    }
    ^ at
}

// The base64 text of `d`, `pad`ded or not.
@ __b64_text ( Slice u ) d b url b pad → String {
    : i n ( slice_len [u] d )
    : i groups / n 3
    : i rem - n * groups 3
    : i size + * groups 4 ? == rem 0 0 ? pad 4 + rem 1
    // One byte more than the text: the NUL behind a String's bytes.
    : ( Vec u ) out ( vec_zeroed [u] + size 1 )
    : ( Slice u ) w ( slice_from_vec [u] out )
    : ~ i at ( __b64_blocks d w url )
    : ~ i o * / at 3 4
    ~ <= at - n 3 {
        : i x + + * # i ( slice_at [u] d at ) 65536 * # i ( slice_at [u] d + at 1 ) 256 # i ( slice_at [u] d + at 2 )
        ( slice_put_u32_le w o
        | | ( __b64_digit >> x 18 url ) << ( __b64_digit & 63 >> x 12 url ) 8
        | << ( __b64_digit & 63 >> x 6 url ) 16 << ( __b64_digit & 63 x url ) 24 )
        = at + at 3
        = o + o 4
    }
    ? > rem 0 {
        : i x + * # i ( slice_at [u] d at ) 65536 * ( slice_byte d + at 1 ) 256
        ( slice_put [u] w o # u ( __b64_digit >> x 18 url ) )
        ( slice_put [u] w + o 1 # u ( __b64_digit & 63 >> x 12 url ) )
        ? == rem 2 { ( slice_put [u] w + o 2 # u ( __b64_digit & 63 >> x 6 url ) ) } {}
        : ~ i k ? pad + rem 1 4
        ~ < k 4 { ( slice_put [u] w + o k # u 61 ) = k + k 1 }  // '='
    } {}
    ( vec_truncate [u] out size )
    ^ ( string_from_vec out )
}

@ b64_encode s str → String { ^ ( __b64_text ( slice_of_str str ) F T ) }

@ b64_encode_len * u str i len → String { ^ ( __b64_text ( slice_from_raw [u] str len ) F T ) }

// A String's bytes, every one of them (an interior NUL included): the
// String's own length, not one its caller could get wrong.
@ b64_encode_string String str → String { ^ ( __b64_text ( string_bytes str ) F T ) }

@ b64_encode_vec ( Vec u ) v → String { ^ ( __b64_text ( slice_from_vec [u] v ) F T ) }

@ b64_url_encode s str → String { ^ ( __b64_text ( slice_of_str str ) T F ) }

// URL-safe, UN-padded base64 over a binary Vec[u]. Unlike
// `b64_url_encode`, the length comes from `vec_len`, not `strlen`, so
// material with embedded 0x00 bytes (a raw HMAC tag or Ed25519
// signature — exactly what JWT base64url-encodes) is encoded whole.
@ b64_url_encode_vec ( Vec u ) v → String { ^ ( __b64_text ( slice_from_vec [u] v ) T F ) }

// URL-safe base64 decode to a binary Vec[u] (tolerates missing padding,
// as JWT segments are unpadded). The decoded bytes may contain 0x00, so
// the result is a Vec, not a String — read it with the `. p k` indexed
// load, never nurl_str_get.
// Standard base64 → owned byte vector. Unlike `b64_decode` (which yields
// a String) this is NUL-safe: the decoded bytes may contain any value,
// including 0, so callers that need raw binary (crypto salts, signatures,
// the SCRAM wire) must use this rather than reading through a String.
@ b64_decode_vec s str → !( Vec u ) ParseErr {
    : !String ParseErr r ( b64_decode str )
    ?? r {
        T sv → {
            : i n ( string_len sv )
            : ( Vec u ) v ( vec_with_cap [u] ? > n 0 n 1 )
            ? > n 0 {
                ( nurl_memcpy ( vec_data [u] v ) # *u ( string_data sv ) n )
                : b _ok ( vec_set_len [u] v n )
            } {}
            ^ @ !( Vec u ) ParseErr { T v }
        }
        F e → { ^ @ !( Vec u ) ParseErr { F e } }
    }
}

@ b64_url_decode_vec s str → !( Vec u ) ParseErr {
    : !String ParseErr r ( b64_url_decode str )
    ?? r {
        T sv → {
            : i n ( string_len sv )
            : ( Vec u ) v ( vec_with_cap [u] ? > n 0 n 1 )
            ? > n 0 {
                ( nurl_memcpy ( vec_data [u] v ) # *u ( string_data sv ) n )
                : b _ok ( vec_set_len [u] v n )
            } {}
            ^ @ !( Vec u ) ParseErr { T v }
        }
        F e → { ^ @ !( Vec u ) ParseErr { F e } }
    }
}

// Returns 0..63, or -1 on non-alphabet byte. `url` selects the URL-safe
// alphabet (62 = '-', 63 = '_'). Padding `=` (61) returns -2.
@ __b64_value i c b url → i {
    ? & >= c 65 <= c 90 { ^ - c 65 } {}  // A-Z → 0..25
    ? & >= c 97 <= c 122 { ^ + 26 - c 97 } {}  // a-z → 26..51
    ? & >= c 48 <= c 57 { ^ + 52 - c 48 } {}  // 0-9 → 52..61
    ? url {
        ? == c 45 { ^ 62 } {}  // '-'
        ? == c 95 { ^ 63 } {}  // '_'
    } {
        ? == c 43 { ^ 62 } {}  // '+'
        ? == c 47 { ^ 63 } {}  // '/'
    }
    ? == c 61 { ^ -2 } {}  // '='
    ^ -1
}

// The decode table of one alphabet — a digit's value, 255 for every byte
// that is not one (whitespace, '=', anything else) — built once per
// process and shared (publish-once slots 8 and 9, the registry is in
// stdlib/std/tls_server.nu).
@ __b64_tab b url → *u {
    : i slot ? url 9 8
    : i cur ( once_published slot )
    ? != cur 0 { ^ # *u ( nurl_peek # s cur 0 ) } {}
    : ( Vec u ) t ( vec_with_cap [u] 256 )
    : ~ i c 0
    ~ < c 256 {
        : i v ( __b64_value c url )
        ( vec_push [u] t # u ? < v 0 255 v )
        = c + c 1
    }
    // The winner lives for the rest of the program.
    : i won ( vec_publish_once [u] slot t )
    ^ # *u ( nurl_peek # s won 0 )
}

// Internal decoder: ignores ASCII whitespace, fills `out` with bytes,
// returns ! v ParseErr. Active alphabet selected by `url`.
//
// Whole quartets of alphabet digits at a digit boundary (no bits pending,
// no padding seen) take the fast path: four table lookups, three bytes
// written straight into room reserved for the whole run. Anything else —
// whitespace, '=', a byte outside the alphabet — goes one byte at a time
// through the general loop, which is the only place an error is decided,
// so the errors are the ones it always gave.
@ __b64_decode_into String out s str b url → !v ParseErr {
    : i len ( nurl_str_len str )
    // Read through a raw pointer: nurl_str_get re-runs strlen on every
    // call, which turns this loop quadratic on big inputs (a 300 KB
    // charsmap blob took seconds).
    : *u P # *u str
    : ~ i pad 0
    : ~ i acc 0
    : ~ i nbits 0
    : ~ i i 0
    : *u tab ( __b64_tab url )
    ~ < i len {
        : ~ b slow T
        ? & & <= + i 4 len == nbits 0 == pad 0 {
            : i maxq / - len i 4
            : *u w ( string_reserve_at out * maxq 3 )
            : ~ i q 0
            : ~ b go T
            ~ & go < q maxq {
                : i v0 # i . tab & 255 # i . P i
                : i v1 # i . tab & 255 # i . P + i 1
                : i v2 # i . tab & 255 # i . P + i 2
                : i v3 # i . tab & 255 # i . P + i 3
                ? > | | | v0 v1 v2 v3 63 { = go F } {
                    : i o * q 3
                    = . w o # u | << v0 2 >> v1 4
                    = . w + o 1 # u & 255 | << v1 4 >> v2 2
                    = . w + o 2 # u & 255 | << v2 6 v3
                    = q + q 1
                    = i + i 4
                }
            }
            ( string_commit out * q 3 )
            = slow == q 0
        } {}
        ? slow {
            : i c & 255 # i . P i
            = i + i 1
            // Skip ASCII whitespace: space, tab, lf, cr, ff, vt
            ? | | | | | == c 32 == c 9 == c 10 == c 13 == c 12 == c 11 {} {
                : i v ( __b64_value c url )
                ? == v -2 {
                    = pad + pad 1
                    ? > pad 2 {
                        ^ @ !v ParseErr { F @ ParseErr { TrailingGarbage } }
                    } {}
                } {
                    ? > pad 0 {
                        // Non-padding char after '=' is malformed.
                        ^ @ !v ParseErr { F @ ParseErr { TrailingGarbage } }
                    } {}
                    ? < v 0 {
                        ^ @ !v ParseErr { F @ ParseErr { BadFormat } }
                    } {}
                    = acc + * acc 64 v
                    = nbits + nbits 6
                    ? >= nbits 8 {
                        = nbits - nbits 8
                        // Bottom-of-byte alignment after consuming 6 bits at a time:
                        // nbits is the residual count after this group (0..5). The
                        // emitted byte is the top 8 bits of `acc`, so shift right by
                        // `nbits` and mask.
                        : i mask - << 1 nbits 1
                        : i byte & 255 >> acc nbits
                        ( string_push_char out byte )
                        = acc & acc mask
                    } {}
                }
            }
        } {}
    }
    // A final group needs at least two alphabet digits. If padding is
    // present it must fill exactly a quartet; accepting "A", "A=" or
    // "AA=" silently turns malformed binary metadata into different bytes.
    ? | == nbits 6 & > pad 0 ! | & == nbits 4 == pad 2 & == nbits 2 == pad 1 {
        ^ @ !v ParseErr { F @ ParseErr { BadFormat } }
    } {}
    // Partial group with non-zero residual bits is malformed.
    ? > nbits 0 {
        ? != acc 0 {
            ^ @ !v ParseErr { F @ ParseErr { BadFormat } }
        } {}
    } {}
    ^ @ !v ParseErr { T 0 }
}

@ b64_decode s str → !String ParseErr {
    : String out ( string_with_cap ( nurl_str_len str ) )
    : !v ParseErr r ( __b64_decode_into out str F )
    ?? r {
        T _ → { ^ @ !String ParseErr { T out } }
        F e → {
            ^ @ !String ParseErr { F e }
        }
    }
}

@ b64_url_decode s str → !String ParseErr {
    : String out ( string_with_cap ( nurl_str_len str ) )
    : !v ParseErr r ( __b64_decode_into out str T )
    ?? r {
        T _ → { ^ @ !String ParseErr { T out } }
        F e → {
            ^ @ !String ParseErr { F e }
        }
    }
}

// ── Base32 (RFC 4648) ───────────────────────────────────────────────
//
// Standard alphabet `A-Z2-7`, padded with `=` to an 8-char boundary.
// This is the alphabet RFC 6238 TOTP secrets use. The decoder is
// case-insensitive, ignores ASCII whitespace, and treats padding as
// optional, so a bare uppercase TOTP secret decodes without massaging.

// Encode index n in 0..31 to its alphabet character.
@ __b32_digit i n → i {
    ? < n 26 { ^ + 65 n } {}  // 'A' + n
    ^ + 50 - n 26  // '2' + (n-26)
}

// Binary-safe emitter. Processes exactly n_in bytes from str, packing
// 5 bits per output char via an MSB-first bit accumulator. Trailing
// bits are zero-padded up to the final 5-bit group; `pad` then appends
// `=` to the next 8-char boundary (count fixed by n_in mod 5).
@ __b32_emit String out s str i n_in b pad → v {
    : *u data # *u str
    : ~ i acc 0
    : ~ i nbits 0
    : ~ i i 0
    ~ < i n_in {
        : i bb & 255 # i . data i
        = acc + * acc 256 bb
        = nbits + nbits 8
        = i + i 1
        ~ >= nbits 5 {
            = nbits - nbits 5
            ( string_push_char out ( __b32_digit & 31 >> acc nbits ) )
            : i mask - << 1 nbits 1
            = acc & acc mask
        }
    }
    ? > nbits 0 {
        // Left-justify the residual bits into a final 5-bit group.
        ( string_push_char out ( __b32_digit & 31 << acc - 5 nbits ) )
    } {}
    ? pad {
        : i rem % n_in 5
        : ~ i padn 0
        ? == rem 1 { = padn 6 } {}
        ? == rem 2 { = padn 4 } {}
        ? == rem 3 { = padn 3 } {}
        ? == rem 4 { = padn 1 } {}
        : ~ i p 0
        ~ < p padn {
            ( string_push_char out 61 )  // '='
            = p + p 1
        }
    } {}
    ( _string_seal out )
}

@ b32_encode s str → String {
    : i len ( nurl_str_len str )
    ^ ( b32_encode_len str len )
}

@ b32_encode_len * u str i len → String {
    : String out ( string_with_cap * 8 + 1 / len 5 )
    ( __b32_emit out str len T )
    ^ out
}

@ b32_encode_vec ( Vec u ) v → String {
    : i len ( vec_len [u] v )
    : s data # s ( vec_data [u] v )
    ^ ( b32_encode_len data len )
}

// Returns 0..31, or -1 on non-alphabet byte. Padding `=` (61) returns
// -2. Both letter cases map to the same value (case-insensitive).
@ __b32_value i c → i {
    ? & >= c 65 <= c 90 { ^ - c 65 } {}  // A-Z → 0..25
    ? & >= c 97 <= c 122 { ^ - c 97 } {}  // a-z → 0..25
    ? & >= c 50 <= c 55 { ^ + 26 - c 50 } {}  // '2'-'7' → 26..31
    ? == c 61 { ^ -2 } {}  // '='
    ^ -1
}

// Internal decoder: ignores ASCII whitespace, fills `out` with bytes,
// returns ! v ParseErr.
@ __b32_decode_into String out s str → !v ParseErr {
    : i len ( nurl_str_len str )
    : ~ i pad 0
    : ~ i acc 0
    : ~ i nbits 0
    : ~ i i 0
    ~ < i len {
        : i c ( nurl_str_at str len i )
        = i + i 1
        // Skip ASCII whitespace: space, tab, lf, cr, ff, vt
        ? | | | | | == c 32 == c 9 == c 10 == c 13 == c 12 == c 11 {} {
            : i v ( __b32_value c )
            ? == v -2 {
                = pad + pad 1
                ? > pad 6 {
                    ^ @ !v ParseErr { F @ ParseErr { TrailingGarbage } }
                } {}
            } {
                ? > pad 0 {
                    // Non-padding char after '=' is malformed.
                    ^ @ !v ParseErr { F @ ParseErr { TrailingGarbage } }
                } {}
                ? < v 0 {
                    ^ @ !v ParseErr { F @ ParseErr { BadFormat } }
                } {}
                = acc + * acc 32 v
                = nbits + nbits 5
                ? >= nbits 8 {
                    = nbits - nbits 8
                    : i mask - << 1 nbits 1
                    : i byte & 255 >> acc nbits
                    ( string_push_char out byte )
                    = acc & acc mask
                } {}
            }
        }
    }
    // Partial group with non-zero residual bits is malformed.
    ? > nbits 0 {
        ? != acc 0 {
            ^ @ !v ParseErr { F @ ParseErr { BadFormat } }
        } {}
    } {}
    ^ @ !v ParseErr { T 0 }
}

@ b32_decode s str → !String ParseErr {
    : String out ( string_with_cap ( nurl_str_len str ) )
    : !v ParseErr r ( __b32_decode_into out str )
    ?? r {
        T _ → { ^ @ !String ParseErr { T out } }
        F e → {
            ^ @ !String ParseErr { F e }
        }
    }
}
