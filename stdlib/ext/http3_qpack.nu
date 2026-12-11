// stdlib/ext/http3_qpack.nu — QPACK field compression (RFC 9204) as
// HTTP/3 uses it here: the static table, field-section decoding and
// encoding, and the encoder / decoder stream instruction parsers.
//
// This endpoint advertises QPACK_MAX_TABLE_CAPACITY = 0 and
// QPACK_BLOCKED_STREAMS = 0, so a peer may never reference or fill a
// dynamic table (RFC 9204 §3.2.3 / §4.1.3); every field line is a
// static-table reference or a literal, and any dynamic-table
// instruction on the encoder stream is QPACK_ENCODER_STREAM_ERROR.
// Huffman-coded strings decode through HPACK's decoder — the code is
// the same (RFC 9204 §4.1.2 / RFC 7541 Appendix B).
//
//   ( qpack_static_name idx ) · ( qpack_static_value idx )     → s   ("" past 98)
//   ( qpack_static_find name value )   → i   exact entry's index; -(k+2) for a name-only
//                                            hit (k its first entry); -1 none
//   ( qpack_decode_section block )      → !( Vec Header ) i    fields, or an HTTP/3 error code
//   ( qpack_encode_section headers )    → ( Vec u )            static index / name reference / literal
//   ( qpack_encoder_instruction buf off ) → i                  -1 need more · -2 error (QPACK_ENCODER_STREAM_ERROR)
//                                                               · else bytes consumed (never: nothing is allowed)
//   ( qpack_decoder_instruction buf off ) → i                  -1 need more · -2 error (QPACK_DECODER_STREAM_ERROR)
//                                                               · else bytes consumed
//
// Error codes (RFC 9204 §8.3): 0x200 QPACK_DECOMPRESSION_FAILED,
// 0x201 QPACK_ENCODER_STREAM_ERROR, 0x202 QPACK_DECODER_STREAM_ERROR.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_hpack.nu`
$ `stdlib/std/quic_varint.nu`

@ qpack_err_decompression_failed → i { ^ 512 }

@ qpack_err_encoder_stream → i { ^ 513 }

@ qpack_err_decoder_stream → i { ^ 514 }

@ qpack_static_table_size → i { ^ 99 }

@ qpack_static_name i idx → s {
    ^ ?? idx {
        0 → `:authority`
        1 → `:path`
        2 → `age`
        3 → `content-disposition`
        4 → `content-length`
        5 → `cookie`
        6 → `date`
        7 → `etag`
        8 → `if-modified-since`
        9 → `if-none-match`
        10 → `last-modified`
        11 → `link`
        12 → `location`
        13 → `referer`
        14 → `set-cookie`
        15 → `:method`
        16 → `:method`
        17 → `:method`
        18 → `:method`
        19 → `:method`
        20 → `:method`
        21 → `:method`
        22 → `:scheme`
        23 → `:scheme`
        24 → `:status`
        25 → `:status`
        26 → `:status`
        27 → `:status`
        28 → `:status`
        29 → `accept`
        30 → `accept`
        31 → `accept-encoding`
        32 → `accept-ranges`
        33 → `access-control-allow-headers`
        34 → `access-control-allow-headers`
        35 → `access-control-allow-origin`
        36 → `cache-control`
        37 → `cache-control`
        38 → `cache-control`
        39 → `cache-control`
        40 → `cache-control`
        41 → `cache-control`
        42 → `content-encoding`
        43 → `content-encoding`
        44 → `content-type`
        45 → `content-type`
        46 → `content-type`
        47 → `content-type`
        48 → `content-type`
        49 → `content-type`
        50 → `content-type`
        51 → `content-type`
        52 → `content-type`
        53 → `content-type`
        54 → `content-type`
        55 → `range`
        56 → `strict-transport-security`
        57 → `strict-transport-security`
        58 → `strict-transport-security`
        59 → `vary`
        60 → `vary`
        61 → `x-content-type-options`
        62 → `x-xss-protection`
        63 → `:status`
        64 → `:status`
        65 → `:status`
        66 → `:status`
        67 → `:status`
        68 → `:status`
        69 → `:status`
        70 → `:status`
        71 → `:status`
        72 → `accept-language`
        73 → `access-control-allow-credentials`
        74 → `access-control-allow-credentials`
        75 → `access-control-allow-headers`
        76 → `access-control-allow-methods`
        77 → `access-control-allow-methods`
        78 → `access-control-allow-methods`
        79 → `access-control-expose-headers`
        80 → `access-control-request-headers`
        81 → `access-control-request-method`
        82 → `access-control-request-method`
        83 → `alt-svc`
        84 → `authorization`
        85 → `content-security-policy`
        86 → `early-data`
        87 → `expect-ct`
        88 → `forwarded`
        89 → `if-range`
        90 → `origin`
        91 → `purpose`
        92 → `server`
        93 → `timing-allow-origin`
        94 → `upgrade-insecure-requests`
        95 → `user-agent`
        96 → `x-forwarded-for`
        97 → `x-frame-options`
        98 → `x-frame-options`
        _ → ``
    }
}

@ qpack_static_value i idx → s {
    ^ ?? idx {
        1 → `/`
        2 → `0`
        4 → `0`
        15 → `CONNECT`
        16 → `DELETE`
        17 → `GET`
        18 → `HEAD`
        19 → `OPTIONS`
        20 → `POST`
        21 → `PUT`
        22 → `http`
        23 → `https`
        24 → `103`
        25 → `200`
        26 → `304`
        27 → `404`
        28 → `503`
        29 → `*/*`
        30 → `application/dns-`
        31 → `gzip, deflate, br`
        32 → `bytes`
        33 → `cache-control`
        34 → `content-type`
        35 → `*`
        36 → `max-age=0`
        37 → `max-age=2592000`
        38 → `max-age=604800`
        39 → `no-cache`
        40 → `no-store`
        41 → `public, max-`
        42 → `br`
        43 → `gzip`
        44 → `application/dns-`
        45 → `application/`
        46 → `application/json`
        47 → `application/x-www-`
        48 → `image/gif`
        49 → `image/jpeg`
        50 → `image/png`
        51 → `text/css`
        52 → `text/html;`
        53 → `text/plain`
        54 → `text/`
        55 → `bytes=0-`
        56 → `max-age=31536000`
        57 → `max-age=31536000;`
        58 → `max-age=31536000;`
        59 → `accept-encoding`
        60 → `origin`
        61 → `nosniff`
        62 → `1; mode=block`
        63 → `100`
        64 → `204`
        65 → `206`
        66 → `302`
        67 → `400`
        68 → `403`
        69 → `421`
        70 → `425`
        71 → `500`
        73 → `FALSE`
        74 → `TRUE`
        75 → `*`
        76 → `get`
        77 → `get, post, options`
        78 → `options`
        79 → `content-length`
        80 → `content-type`
        81 → `get`
        82 → `post`
        83 → `clear`
        85 → `script-src 'none';`
        86 → `1`
        91 → `prefetch`
        93 → `*`
        94 → `1`
        97 → `deny`
        98 → `sameorigin`
        _ → ``
    }
}

@ __qpk_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

// A QPACK string: `H` is bit (prefix_bits) of the first byte, the
// length is a prefix_bits-bit integer, then the bytes (Huffman when H).
: QpackStr { String value i consumed }

@ __qpack_read_string ( Vec u ) buf i off i prefix_bits → !QpackStr i {
    : i n ( vec_len [u] buf )
    ? >= off n { ^ @ !QpackStr i { F ( qpack_err_decompression_failed ) } } {}
    : i hbit << 1 prefix_bits
    : b huffman != 0 & ( __qpk_bget buf off ) hbit
    : ~ i length 0
    : ~ i lc 0
    ?? ( hpack_decode_int buf off prefix_bits ) {
        T iv → { = length . iv value = lc . iv consumed }
        F _ → { ^ @ !QpackStr i { F ( qpack_err_decompression_failed ) } }
    }
    : i data_off + off lc
    ? | < length 0 < - n data_off length { ^ @ !QpackStr i { F ( qpack_err_decompression_failed ) } } {}
    ? > length 65536 { ^ @ !QpackStr i { F ( qpack_err_decompression_failed ) } } {}
    ? huffman {
        ?? ( _hpack_huffman_decode buf data_off length ) {
            T text → { ^ @ !QpackStr i { T @ QpackStr { text + lc length } } }
            F _ → { ^ @ !QpackStr i { F ( qpack_err_decompression_failed ) } }
        }
    } {}
    : String s ( string_with_cap length )
    : *u p ( vec_data [u] buf )
    ( string_push_bytes s # *u + # i p data_off length )
    ^ @ !QpackStr i { T @ QpackStr { s + lc length } }
}

@ __qpack_fail ( Vec Header ) hs i code → !( Vec Header ) i {
    ^ @ !( Vec Header ) i { F code }
}

// Decode one encoded field section (RFC 9204 §4.5).
@ qpack_decode_section ( Vec u ) block → !( Vec Header ) i {
    : ( Vec Header ) hs ( vec_new [Header] )
    : i n ( vec_len [u] block )
    // prefix: Required Insert Count (8-bit prefix), then S + Delta Base (7-bit)
    : ~ i off 0
    ?? ( hpack_decode_int block 0 8 ) {
        T iv → {
            // with no dynamic table the encoded count must be 0
            ? != . iv value 0 { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) } {}
            = off . iv consumed
        }
        F _ → { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) }
    }
    ?? ( hpack_decode_int block off 7 ) {
        T iv → { = off + off . iv consumed }
        F _ → { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) }
    }
    ~ < off n {
        : i b ( __qpk_bget block off )
        ? != & b 128 0 {
            // Indexed Field Line: 1 T index(6+)
            ? == & b 64 0 { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) } {}
            : ~ i idx 0
            ?? ( hpack_decode_int block off 6 ) {
                T iv → { = idx . iv value = off + off . iv consumed }
                F _ → { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) }
            }
            ? >= idx ( qpack_static_table_size ) { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) } {}
            ( vec_push [Header] hs ( header_new ( qpack_static_name idx ) ( qpack_static_value idx ) ) )
        } {
            ? != & b 64 0 {
                // Literal Field Line with Name Reference: 01 N T index(4+), value
                ? == & b 16 0 { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) } {}
                : ~ i idx 0
                ?? ( hpack_decode_int block off 4 ) {
                    T iv → { = idx . iv value = off + off . iv consumed }
                    F _ → { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) }
                }
                ? >= idx ( qpack_static_table_size ) { ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) ) } {}
                ?? ( __qpack_read_string block off 7 ) {
                    T vs → {
                        ( vec_push [Header] hs ( header_new ( qpack_static_name idx ) ( string_data . vs value ) ) )
                        = off + off . vs consumed
                    }
                    F e → { ^ ( __qpack_fail hs e ) }
                }
            } {
                ? != & b 32 0 {
                    // Literal Field Line with Literal Name: 001 N H name_len(3+) name, value
                    ?? ( __qpack_read_string block off 3 ) {
                        T ns → {
                            = off + off . ns consumed
                            ?? ( __qpack_read_string block off 7 ) {
                                T vs → {
                                    ( vec_push [Header] hs ( header_new ( string_data . ns value ) ( string_data . vs value ) ) )
                                    = off + off . vs consumed
                                }
                                F e → { ^ ( __qpack_fail hs e ) }
                            }
                        }
                        F e → { ^ ( __qpack_fail hs e ) }
                    }
                } {
                    // 0001 post-base index / 0000 post-base name reference:
                    // both need a dynamic table this endpoint never has.
                    ^ ( __qpack_fail hs ( qpack_err_decompression_failed ) )
                }
            }
        }
    }
    ^ @ !( Vec Header ) i { T hs }
}

// Exact static match → index; name-only match → name reference; else
// literal. Values as-is (no Huffman). The prefix is 0x00 0x00 (Required
// Insert Count 0, Base 0).
// The static table's names by length: the first index of each name
// that long, two letters an index (k = 26·(a - 'A') + (b - 'A')).
@ __qpk_by_len i n → s {
    ^ ?? n {
        3 → `AC`
        4 → `AGAHALCH`
        5 → `ABCD`
        6 → `AFBDDMDO`
        7 → `ANAPAWAYDFDN`
        8 → `AMDL`
        9 → `DJDK`
        10 → `AAAODIDR`
        12 → `BS`
        13 → `AJAKBGBKDG`
        14 → `AE`
        15 → `BFCUDSDT`
        16 → `BQCK`
        17 → `AI`
        19 → `ADDP`
        22 → `CJ`
        23 → `DH`
        25 → `CEDQ`
        27 → `BJ`
        28 → `BHCY`
        29 → `DBDD`
        30 → `DC`
        32 → `CV`
        _ → ``
    }
}

// Every index of the name whose first entry is `k0`, the same way
// ("" for a name with one entry).
@ __qpk_same i k0 → s {
    ^ ?? k0 {
        15 → `APAQARASATAUAV`
        22 → `AWAX`
        24 → `AYAZBABBBCCLCMCNCOCPCQCRCSCT`
        29 → `BDBE`
        33 → `BHBICX`
        36 → `BKBLBMBNBOBP`
        42 → `BQBR`
        44 → `BSBTBUBVBWBXBYBZCACBCC`
        56 → `CECFCG`
        59 → `CHCI`
        73 → `CVCW`
        76 → `CYCZDA`
        81 → `DDDE`
        97 → `DTDU`
        _ → ``
    }
}

@ __qpk_at s list i k → i { ^ + * - ( nurl_str_get list * 2 k ) 65 26 - ( nurl_str_get list + * 2 k 1 ) 65 }

// Exact static match → index; name-only match → -(k+2) of the name's
// first entry (k = 0, :authority, is told apart from "no hit"); else -1.
// The names as long as this one, then this name's entries: a few
// comparisons, never a walk of the table.
@ qpack_static_find s name s value → i {
    : s cands ( __qpk_by_len ( nurl_str_len name ) )
    : i nc / ( nurl_str_len cands ) 2
    : ~ i c 0
    ~ < c nc {
        : i k0 ( __qpk_at cands c )
        ? != 0 ( nurl_str_eq ( qpack_static_name k0 ) name ) {
            : s same ( __qpk_same k0 )
            : i ns / ( nurl_str_len same ) 2
            ? == ns 0 {
                ? != 0 ( nurl_str_eq ( qpack_static_value k0 ) value ) { ^ k0 } {}
                ^ - - 0 k0 2
            } {}
            : ~ i j 0
            ~ < j ns {
                : i k ( __qpk_at same j )
                ? != 0 ( nurl_str_eq ( qpack_static_value k ) value ) { ^ k } {}
                = j + j 1
            }
            ^ - - 0 k0 2
        } {}
        = c + c 1
    }
    ^ -1
}

@ __qpack_push_string ( Vec u ) out i prefix_bits i first_or s text → v {
    : i n ( nurl_str_len text )
    ( hpack_encode_int out prefix_bits first_or n )
    ? > n 0 { ( bytes_extend_str out text ) } {}
}

@ qpack_encode_section ( Vec Header ) headers → ( Vec u ) {
    // sized once: the prefix, and each field at most its two strings and
    // their length prefixes
    : ~ i need 2
    : i nh0 ( vec_len [Header] headers )
    : ~ i k0 0
    ~ < k0 nh0 {
        : Header h0 ( vec_at [Header] headers k0 )
        = need + + need ( string_len . h0 name ) + ( string_len . h0 value ) 12
        = k0 + k0 1
    }
    : ( Vec u ) out ( vec_with_cap [u] need )
    ( vec_push [u] out # u 0 )
    ( vec_push [u] out # u 0 )
    : i nh ( vec_len [Header] headers )
    : *Header hp ( vec_data [Header] headers )
    : ~ i k 0
    ~ < k nh {
        : Header h . hp k
        : s nm ( string_data . h name )
        : s vl ( string_data . h value )
        : i f ( qpack_static_find nm vl )
        ? >= f 0 {
            ( hpack_encode_int out 6 192 f )
        } {
            ? <= f -2 {
                : i idx - - 0 f 2
                ( hpack_encode_int out 4 80 idx )
                ( __qpack_push_string out 7 0 vl )
            } {
                ( __qpack_push_string out 3 32 nm )
                ( __qpack_push_string out 7 0 vl )
            }
        }
        = k + k 1
    }
    ^ out
}

// Encoder stream (RFC 9204 §4.3), read by the decoder side (us). With
// a zero dynamic-table capacity every instruction is a violation
// except Set Dynamic Table Capacity 0.
@ qpack_encoder_instruction ( Vec u ) buf i off → i {
    : i n ( vec_len [u] buf )
    ? >= # u64 off # u64 n { ? < off 0 { ^ -2 } {} ^ -1 } {}
    : i b ( __qpk_bget buf off )
    ? != & b 128 0 { ^ -2 } {}
    ? != & b 64 0 { ^ -2 } {}
    ? != & b 32 0 {
        // Set Dynamic Table Capacity: 001 capacity(5+)
        ?? ( hpack_decode_int buf off 5 ) {
            T iv → { ? > . iv value 0 { ^ -2 } {} ^ . iv consumed }
            F e → { ^ ? ( __qpack_truncated e ) -1 -2 }
        }
    } {}
    // Duplicate: 000 index(5+)
    ^ -2
}

@ __qpack_truncated HpackErr e → b {
    ^ ?? e { HpackTruncated → T _ → F }
}

// Decoder stream (RFC 9204 §4.4), read by the encoder side (us).
@ qpack_decoder_instruction ( Vec u ) buf i off → i {
    : i n ( vec_len [u] buf )
    ? >= # u64 off # u64 n { ? < off 0 { ^ -2 } {} ^ -1 } {}
    : i b ( __qpk_bget buf off )
    ? != & b 128 0 {
        // Section Acknowledgment: 1 stream id(7+) — we never send a
        // section that needs one, so any ack is unexpected (§4.4.1)
        ?? ( hpack_decode_int buf off 7 ) {
            T iv → { ^ -2 }
            F e → { ^ ? ( __qpack_truncated e ) -1 -2 }
        }
    } {}
    ? != & b 64 0 {
        // Stream Cancellation: 01 stream id(6+)
        ?? ( hpack_decode_int buf off 6 ) {
            T iv → { ^ . iv consumed }
            F e → { ^ ? ( __qpack_truncated e ) -1 -2 }
        }
    } {}
    // Insert Count Increment: 00 increment(6+); 0 is an error (§4.4.3)
    ?? ( hpack_decode_int buf off 6 ) {
        T iv → { ? == . iv value 0 { ^ -2 } {} ^ -2 }
        F e → { ^ ? ( __qpack_truncated e ) -1 -2 }
    }
}
