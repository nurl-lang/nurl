// stdlib/ext/http2_hpack.nu — RFC 7541 HPACK header compression for HTTP/2.
//
// Server-side codec covering the full HPACK semantic surface:
//
//   - 61-entry static table (RFC 7541 Appendix A)
//   - Dynamic table with size-based FIFO eviction (§4.1, §4.2, §4.3)
//   - N-bit prefix-encoded integers (§5.1)
//   - String literals — raw OR Huffman-encoded (§5.2)
//   - All six header-field representations (§6):
//       6.1 indexed
//       6.2.1 literal with incremental indexing (name indexed | new name)
//       6.2.2 literal without indexing
//       6.2.3 literal never indexed
//       6.3 dynamic table size update
//   - Huffman decoder (RFC 7541 Appendix B) — required because most
//     real clients (curl, Chrome, Firefox) Huffman-encode by default.
//   - Encoder operates without Huffman (literal strings) — simpler
//     and the size difference for the small server-emitted headers
//     (status + content-type + content-length + a handful of cookies)
//     is well under the SETTINGS_MAX_HEADER_LIST_SIZE budget.
//
// Memory model: Header pairs use the existing `Header` type from
// stdlib/ext/http.nu (String name, String value, both OWNED). Caller
// frees the returned ( Vec Header ) via `headers_free`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http2_frame.nu`

// ── Errors ────────────────────────────────────────────────────────────

: | HpackErr {
    HpackIntegerOverflow  // §5.1 — encoded integer wouldn't fit i64
    HpackTruncated  // input ended mid-field
    HpackBadIndex  // static/dynamic table lookup out of range
    HpackBadHuffman  // invalid Huffman code OR EOS within data
    HpackTableSizeExceeded  // dynamic table size update > peer limit
    HpackListTooLarge  // decoded header list exceeded the size cap (bomb guard)
    HpackOther
}

@ hpack_err_name HpackErr e → s {
    ^ ?? e {
        HpackIntegerOverflow → `HpackIntegerOverflow`
        HpackTruncated → `HpackTruncated`
        HpackBadIndex → `HpackBadIndex`
        HpackBadHuffman → `HpackBadHuffman`
        HpackTableSizeExceeded → `HpackTableSizeExceeded`
        HpackListTooLarge → `HpackListTooLarge`
        HpackOther → `HpackOther`
    }
}

// Hard cap on the cumulative DECODED header-list size (RFC 7541 §4.1
// accounting: name + value + 32 per entry). The encoded header block is
// already bounded by the caller (http2_conn caps it at 64 KiB), but HPACK
// indexing lets a few KiB of indexed references to a ~4 KiB dynamic-table
// entry expand to >100 MiB of decoded headers — the classic HPACK bomb
// (decompression amplification). Bounding the decoded total here defends
// BOTH the server (request headers) and the client (response headers).
// 2 MiB is far beyond any legitimate header set yet caps the blast radius;
// the +32 per-entry term also bounds the entry COUNT (2 MiB / 32 ≈ 64 K),
// so a flood of tiny headers can't explode the Header vector either.
@ hpack_max_decoded_bytes → i { ^ 2097152 }

// Ceiling on any decoded HPACK integer (RFC 7541 §5.1). Every integer we
// decode is a table index or a string length, both bounded far below this
// by the 16 KiB frame / 4 KiB table limits. Capping the accumulator here
// keeps `value` from ever wrapping a 64-bit signed int (the classic HPACK
// integer overflow → negative length → wild-pointer read) — the guard is
// applied to the running total, before the next continuation byte, so the
// accumulator never grows past 2^31-1 regardless of how many 0xFF bytes a
// peer sends.
@ hpack_max_int → i { ^ 2147483647 }

// ── Static table (RFC 7541 Appendix A) ───────────────────────────────

@ hpack_static_table_size → i { ^ 61 }

@ hpack_static_name i idx → s {
    ^ ?? idx {
        1 → `:authority`
        2 → `:method`
        3 → `:method`
        4 → `:path`
        5 → `:path`
        6 → `:scheme`
        7 → `:scheme`
        8 → `:status`
        9 → `:status`
        10 → `:status`
        11 → `:status`
        12 → `:status`
        13 → `:status`
        14 → `:status`
        15 → `accept-charset`
        16 → `accept-encoding`
        17 → `accept-language`
        18 → `accept-ranges`
        19 → `accept`
        20 → `access-control-allow-origin`
        21 → `age`
        22 → `allow`
        23 → `authorization`
        24 → `cache-control`
        25 → `content-disposition`
        26 → `content-encoding`
        27 → `content-language`
        28 → `content-length`
        29 → `content-location`
        30 → `content-range`
        31 → `content-type`
        32 → `cookie`
        33 → `date`
        34 → `etag`
        35 → `expect`
        36 → `expires`
        37 → `from`
        38 → `host`
        39 → `if-match`
        40 → `if-modified-since`
        41 → `if-none-match`
        42 → `if-range`
        43 → `if-unmodified-since`
        44 → `last-modified`
        45 → `link`
        46 → `location`
        47 → `max-forwards`
        48 → `proxy-authenticate`
        49 → `proxy-authorization`
        50 → `range`
        51 → `referer`
        52 → `refresh`
        53 → `retry-after`
        54 → `server`
        55 → `set-cookie`
        56 → `strict-transport-security`
        57 → `transfer-encoding`
        58 → `user-agent`
        59 → `vary`
        60 → `via`
        61 → `www-authenticate`
        _ → ``
    }
}

@ hpack_static_value i idx → s {
    ^ ?? idx {
        2 → `GET`
        3 → `POST`
        4 → `/`
        5 → `/index.html`
        6 → `http`
        7 → `https`
        8 → `200`
        9 → `204`
        10 → `206`
        11 → `304`
        12 → `400`
        13 → `404`
        14 → `500`
        16 → `gzip, deflate`
        _ → ``
    }
}

// ── Dynamic table (RFC 7541 §2.3.2, §4) ──────────────────────────────
//
// FIFO ring of header pairs. Each entry's "size" per §4.1 is
//    name_len + value_len + 32
// Eviction (§4.4): when an insertion would push the cumulative size
// above max_size, evict from the back (oldest end) until it fits OR
// the table is empty. An entry larger than max_size by itself causes
// the whole table to drain — that's spec-mandated.
//
// Indexing (§2.3.3): the combined index space is
//    1..static_size                      → static table (1-indexed)
//    static_size+1..static_size+dyn_len  → dynamic table, newest first
// so a newly-added dynamic entry takes index 62 (= static_size+1) and
// pushes existing dynamic entries one slot higher.

: HpackDynTable {
    ( Vec Header ) entries  // OWNED; index 0 = newest
    i current_size  // sum of (name_len + value_len + 32)
    i max_size  // peer-set via SETTINGS_HEADER_TABLE_SIZE
}

@ hpack_dyn_new i max_size → HpackDynTable {
    ^ @ HpackDynTable { ( vec_new [Header] ) 0 max_size }
}

@ hpack_dyn_free sink HpackDynTable t → v {}

@ hpack_dyn_len HpackDynTable t → i { ^ ( vec_len [Header] . t entries ) }

@ __hpack_entry_size Header h → i {
    ^ + ( string_len . h name ) + ( string_len . h value ) 32
}

// Evict from the back until current_size + incoming ≤ max_size.
@ __hpack_dyn_evict inout HpackDynTable t i incoming → v {
    : ~ b done F
    ~ ! done {
        : i n ( vec_len [Header] . t entries )
        ? == n 0 { = done T } {
            ? <= + . t current_size incoming . t max_size
            { = done T } {
                : ?Header tail ( vec_pop [Header] . t entries )
                ?? tail {
                    T th → {
                        : i sz ( __hpack_entry_size th )
                        = . t current_size - . t current_size sz
                    }
                    F _ → { = done T }
                }
            }
        }
    }
}

// Insert a header at the FRONT of the dynamic table. Owns name + value
// (caller transfers ownership). If the entry alone is larger than
// max_size, the table is fully drained per §4.4.
@ hpack_dyn_insert inout HpackDynTable t s name s value → v {
    : Header h ( header_new name value )
    : i sz ( __hpack_entry_size h )
    ( __hpack_dyn_evict t sz )
    ? > sz . t max_size {
        ^
    } {}
    ( vec_insert [Header] . t entries 0 h )
    = . t current_size + . t current_size sz
}

// Resize: typically called when peer sends a "dynamic table size update"
// header field (§6.3) lowering our max. Evicts to fit the new ceiling.
@ hpack_dyn_set_max inout HpackDynTable t i new_max → v {
    = . t max_size new_max
    ( __hpack_dyn_evict t 0 )
}

// Lookup by combined HPACK index (1-indexed). Static range first, then
// dynamic. Returns an OWNED Header (caller `header_free`s) or None
// when out of range.
@ hpack_dyn_lookup HpackDynTable t i hidx → ?Header {
    ? <= hidx 0 { ^ @ ?Header { F # Header 0 } } {}
    : i ss ( hpack_static_table_size )
    ? <= hidx ss {
        ^ @ ?Header {
            T ( header_new ( hpack_static_name hidx )
            ( hpack_static_value hidx ) )
        }
    } {}
    : i didx - hidx + ss 1
    : i n ( vec_len [Header] . t entries )
    ? >= didx n { ^ @ ?Header { F # Header 0 } } {}
    : ?Header got ( vec_get [Header] . t entries didx )
    ?? got {
        T h → { ^ @ ?Header { T ( header_new ( string_data . h name )
                ( string_data . h value ) ) } }
        F _ → { ^ @ ?Header { F # Header 0 } }
    }
}

// ── Integer codec (RFC 7541 §5.1) ────────────────────────────────────
//
// Variable-length integer with an N-bit prefix.
//   if value < (2^N - 1):
//     emit value in the N-bit prefix
//   else:
//     fill the N-bit prefix with (2^N - 1)
//     emit (value - (2^N - 1)) in continuation bytes:
//       repeat: emit (rem & 0x7F) | (more ? 0x80 : 0), rem >>= 7

@ __hpack_pow2 i n → i {
    : ~ i r 1
    : ~ i k 0
    ~ < k n { = r * r 2 = k + k 1 }
    ^ r
}

// Encode `value` with `prefix_bits` (1..8) bit prefix. The first byte's
// high (8 - prefix_bits) bits are filled with `first_byte_or` so the
// caller can pre-stamp the representation flags.
@ hpack_encode_int ( Vec u ) out i prefix_bits i first_byte_or i value → v {
    : i max_prefix - ( __hpack_pow2 prefix_bits ) 1
    ? < value max_prefix {
        ( vec_push [u] out # u | first_byte_or value )
    } {
        ( vec_push [u] out # u | first_byte_or max_prefix )
        : ~ i rem - value max_prefix
        ~ >= rem 128 {
            ( vec_push [u] out # u | & rem 127 128 )
            = rem >> rem 7
        }
        ( vec_push [u] out # u rem )
    }
}

: HpackInt { i value i consumed }

// Decode at offset `from`. Returns HpackTruncated if input ends
// mid-continuation; HpackIntegerOverflow if more than 10 continuation
// bytes (a malicious peer could otherwise force an unbounded shift).
@ hpack_decode_int ( Vec u ) buf i from i prefix_bits → !HpackInt HpackErr {
    : i n ( vec_len [u] buf )
    // one unsigned compare catches both a negative `from` and the end
    ? >= # u64 from # u64 n {
        ? < from 0 { ^ @ !HpackInt HpackErr { F HpackOther } } {}
        ^ @ !HpackInt HpackErr { F HpackTruncated }
    } {}
    : *u p ( vec_data [u] buf )
    : i max_prefix - ( __hpack_pow2 prefix_bits ) 1
    : i first & # i . p from max_prefix
    ? < first max_prefix {
        ^ @ !HpackInt HpackErr {
            T @ HpackInt { first 1 }
        }
    } {}
    : ~ i value max_prefix
    : ~ i shift 0
    : ~ i k + from 1
    : ~ b done F
    : ~ b ok T
    : ~ b overflow F
    ~ & ok ! done {
        ? >= k n { = ok F = done T } {
            : i b # i . p k
            = value + value << & b 127 shift
            = shift + shift 7
            // Bound the accumulator BEFORE consuming another byte: any
            // value past 2^31-1 (or wrapped negative) is a malicious
            // integer, not a real length/index. This must fire ahead of
            // the shift>63 test so a value bomb that stays under 63 bits
            // of shift is still rejected.
            ? | < value 0 > value ( hpack_max_int ) { = ok F = done T = overflow T } {
                ? > shift 63 { = ok F = done T = overflow T } {}
                ? == 0 & b 128 { = done T } {}
                = k + k 1
            }
        }
    }
    ? ! ok {
        ? overflow {
            ^ @ !HpackInt HpackErr { F HpackIntegerOverflow }
        } {}
        ^ @ !HpackInt HpackErr { F HpackTruncated }
    } {}
    ^ @ !HpackInt HpackErr {
        T @ HpackInt { value - k from }
    }
}

// ── String codec (RFC 7541 §5.2) ─────────────────────────────────────

: HpackString { String value i consumed }

@ hpack_decode_string ( Vec u ) buf i from → !HpackString HpackErr {
    : i n ( vec_len [u] buf )
    ? >= # u64 from # u64 n {
        ? < from 0 { ^ @ !HpackString HpackErr { F HpackOther } } {}
        ^ @ !HpackString HpackErr { F HpackTruncated }
    } {}
    : *u p ( vec_data [u] buf )
    : i first # i . p from
    : b huffman != 0 & first 128
    : !HpackInt HpackErr li ( hpack_decode_int buf from 7 )
    : ~ i length 0
    : ~ i len_consumed 0
    ?? li {
        T iv → { = length . iv value = len_consumed . iv consumed }
        F e → { ^ @ !HpackString HpackErr { F e } }
    }
    : i data_off + from len_consumed
    // Defence in depth against an integer-decode that slipped a negative
    // or absurd length through: a length < 0 or a data_off past the
    // buffer would make the `n - data_off < length` test below pass on a
    // wrapped comparison and later index the buffer at a wild offset.
    ? | < length 0 > data_off n {
        ^ @ !HpackString HpackErr { F HpackTruncated }
    } {}
    ? < - n data_off length {
        ^ @ !HpackString HpackErr { F HpackTruncated }
    } {}
    ? ! huffman {
        // A literal is its bytes: one copy into an exact-size String.
        ^ @ !HpackString HpackErr {
            T @ HpackString { ( string_from_bytes # *u + # i p data_off length ) + len_consumed length }
        }
    } {}
    : !String HpackErr hr ( _hpack_huffman_decode buf data_off length )
    ?? hr {
        T text → { ^ @ !HpackString HpackErr { T @ HpackString { text + len_consumed length } } }
        F e → { ^ @ !HpackString HpackErr { F e } }
    }
}

// Encode literal (no Huffman). Server-side default — see file header.
@ hpack_encode_string ( Vec u ) out s text → v {
    : i n ( nurl_str_len text )
    ( hpack_encode_int out 7 0 n )
    ? > n 0 { ( bytes_extend_str out text ) } {}
}

// ── Header field representations (RFC 7541 §6) ────────────────────────

: HpackDecoded {
    ( Vec Header ) headers
}

@ hpack_decoded_free sink HpackDecoded d → v {}

: HpackLitResult {
    String name
    String value
    i consumed
}

@ hpack_decode_block ( Vec u ) buf inout HpackDynTable dyn → !HpackDecoded HpackErr {
    : i n ( vec_len [u] buf )
    : ~ ( Vec Header ) hdrs ( vec_new [Header] )
    : ~ i off 0
    : ~ b done F
    : ~ b ok T
    : ~ HpackErr last_err HpackOther
    // Cumulative decoded-list size (RFC 7541 §4.1 accounting) — bomb guard,
    // see hpack_max_decoded_bytes.
    : ~ i total_decoded 0
    // RFC 7541 §4.2 — dynamic table size update MUST occur at the start
    // of the header block, never after a literal/indexed field. Track
    // whether any non-size-update has been processed.
    : ~ b seen_field F
    ~ & ok < off n {
        : *u p ( vec_data [u] buf )
        : i b0 # i . p off
        ? != 0 & b0 128 {
            // 6.1 Indexed
            : !HpackInt HpackErr ir ( hpack_decode_int buf off 7 )
            ?? ir {
                T iv → {
                    : ?Header opt ( hpack_dyn_lookup dyn . iv value )
                    ?? opt {
                        T h → {
                            = total_decoded + total_decoded
                            + + ( string_len . h name ) ( string_len . h value ) 32
                            ( vec_push [Header] hdrs h )
                        }
                        F _ → { = last_err HpackBadIndex = ok F }
                    }
                    = off + off . iv consumed
                    = seen_field T
                }
                F e → { = last_err e = ok F }
            }
        } {
            ? != 0 & b0 64 {
                // 6.2.1 Literal with Incremental Indexing
                : !HpackLitResult HpackErr lr ( __hpack_decode_lit_call buf off 6 T dyn )
                ?? lr {
                    T lr_ → {
                        = total_decoded + total_decoded
                        + + ( string_len . lr_ name ) ( string_len . lr_ value ) 32
                        ( vec_push [Header] hdrs ( header_new
                        ( string_data . lr_ name )
                        ( string_data . lr_ value ) ) )
                        ( hpack_dyn_insert dyn ( string_data . lr_ name ) ( string_data . lr_ value ) )
                        = off + off . lr_ consumed
                        = seen_field T
                    }
                    F e → { = last_err e = ok F }
                }
            } {
                ? != 0 & b0 32 {
                    // 6.3 Dynamic Table Size Update — MUST be at the very
                    // start of the header block (§4.2). After any field
                    // has been decoded, a size update is a malformed
                    // representation.
                    ? seen_field {
                        = last_err HpackOther = ok F
                    } {
                        : !HpackInt HpackErr ir ( hpack_decode_int buf off 5 )
                        ?? ir {
                            T iv → {
                                // §4.2 — new size MUST be ≤ our advertised
                                // SETTINGS_HEADER_TABLE_SIZE. We advertise
                                // h2_default_header_table_size (4096) and
                                // never raise it in our SETTINGS, so use
                                // that as the fixed upper bound. (The
                                // current table's max_size can be lower
                                // than the ceiling because of a previous
                                // size update, but peers may still raise
                                // back up to the ceiling.)
                                ? > . iv value ( h2_default_header_table_size ) {
                                    = last_err HpackOther = ok F
                                } {
                                    ( hpack_dyn_set_max dyn . iv value )
                                    = off + off . iv consumed
                                }
                            }
                            F e → { = last_err e = ok F }
                        }
                    }
                } {
                    // 6.2.2 (top 4 = 0000) or 6.2.3 (top 4 = 0001) —
                    // both are "literal, do NOT add to dyn table".
                    : !HpackLitResult HpackErr lr ( __hpack_decode_lit_call buf off 4 F dyn )
                    ?? lr {
                        T lr_ → {
                            = total_decoded + total_decoded
                            + + ( string_len . lr_ name ) ( string_len . lr_ value ) 32
                            ( vec_push [Header] hdrs ( header_new
                            ( string_data . lr_ name )
                            ( string_data . lr_ value ) ) )
                            = off + off . lr_ consumed
                            = seen_field T
                        }
                        F e → { = last_err e = ok F }
                    }
                }
            }
        }
        // Bomb guard — abort as soon as the decoded list blows the cap.
        ? & ok > total_decoded ( hpack_max_decoded_bytes ) {
            = last_err HpackListTooLarge = ok F
        } {}
        ? >= off n { = done T } {}
    }
    ? ! ok {
        // `dyn` stays the caller's (updated in place): it frees it, e.g.
        // h2_conn_free after the COMPRESSION_ERROR GOAWAY (RFC 9113 §4.3).
        ^ @ !HpackDecoded HpackErr { F last_err }
    } {}
    ^ @ !HpackDecoded HpackErr {
        T @ HpackDecoded { hdrs }
    }
}

// Decode a literal-field representation starting at `off`. `prefix_bits`
// is 6 for §6.2.1, 4 for §6.2.2 / §6.2.3. `dyn` is only read (indexed
// names); with `indexing` the caller inserts the field into its table.
@ __hpack_decode_lit_call ( Vec u ) buf i off i prefix_bits b indexing HpackDynTable dyn → !HpackLitResult HpackErr {
    : !HpackInt HpackErr ni ( hpack_decode_int buf off prefix_bits )
    : ~ i name_idx 0
    : ~ i cur_off 0
    ?? ni {
        T iv → { = name_idx . iv value = cur_off + off . iv consumed }
        F e → { ^ @ !HpackLitResult HpackErr { F e } }
    }
    : ~ String name ( string_new )
    ? > name_idx 0 {
        : ?Header opt ( hpack_dyn_lookup dyn name_idx )
        ?? opt {
            T h → {
                = name ( string_from ( string_data . h name ) )
            }
            F _ → { ^ @ !HpackLitResult HpackErr { F HpackBadIndex } }
        }
    } {
        : !HpackString HpackErr ns ( hpack_decode_string buf cur_off )
        ?? ns {
            T hs → {
                = name . hs value
                = cur_off + cur_off . hs consumed
            }
            F e → { ^ @ !HpackLitResult HpackErr { F e } }
        }
    }
    : ~ String value ( string_new )
    : !HpackString HpackErr vs ( hpack_decode_string buf cur_off )
    ?? vs {
        T hs → {
            = value . hs value
            = cur_off + cur_off . hs consumed
        }
        F e → {
            ^ @ !HpackLitResult HpackErr { F e }
        }
    }
    // The caller inserts into its table when `indexing` (it owns the
    // table; this only reads it).
    ^ @ !HpackLitResult HpackErr {
        T @ HpackLitResult { name value - cur_off off }
    }
}

// Internal: lowercase a header-field name into `out` (cleared first; the
// encoders keep one scratch String for the whole header list, so a name
// costs no allocation). RFC 9113 §8.2.2 mandates header field names be
// sent in lowercase ("A request or response containing uppercase header
// field names MUST be treated as malformed"). Pseudo-headers like
// `:status` pass through unchanged (the ':' is below 'A').
@ __hpack_lower_name_into String out s name → s {
    ( string_clear out )
    : i n ( nurl_str_len name )
    : *u sp # *u name
    : ~ i k 0
    ~ < k n {
        : ~ i c & # i . sp k 255
        ? & >= c 65 <= c 90 { = c + c 32 } {}
        ( string_push_char out c )
        = k + k 1
    }
    ^ ( string_data out )
}

// ── Encoder (literal, no Huffman, no indexing) ───────────────────────
@ hpack_encode_headers ( Vec Header ) headers → ( Vec u ) {
    : i n ( vec_len [Header] headers )
    : ( Vec u ) out ( vec_with_cap [u] * n 32 )
    : *Header hp ( vec_data [Header] headers )
    : String lc ( string_with_cap 32 )
    : ~ i k 0
    ~ < k n {
        : Header h . hp k
        ( vec_push [u] out # u 0 )
        ( hpack_encode_string out ( __hpack_lower_name_into lc ( string_data . h name ) ) )
        ( hpack_encode_string out ( string_data . h value ) )
        = k + k 1
    }
    ^ out
}

// ── Encoder with indexing (RFC 7541 §6.1 / §6.2.1 / §6.3) ────────────
//
// Encodes against `dyn`, the encoder's mirror of the PEER's decoding
// table: both ends apply the same insertions in the same order (§2.3.2),
// so an index we emit means the same field on the other side. Per field:
//   * exact (name, value) match, static or dynamic → Indexed (§6.1):
//     one byte for the static table, one or two for the dynamic one;
//   * otherwise → Literal with Incremental Indexing (§6.2.1): the name as
//     an index when a table has it, else as a literal string; the value
//     as a literal string; and the pair is inserted into `dyn`, so the
//     next response's identical header costs one byte;
//   * a field too large to ever fit the table → Literal without Indexing
//     (§6.2.2) and no insertion (inserting would only empty the table).
// `size_update` >= 0 emits a Dynamic Table Size Update (§6.3) first —
// mandatory at the start of the first block after the peer lowered
// SETTINGS_HEADER_TABLE_SIZE. Names go out lowercased (RFC 9113 §8.2.1);
// strings are literal, not Huffman-coded.

: HpackEncoded {
    ( Vec u ) block
}

// Combined HPACK index of an exact (name, value) match — static table
// first (1..61), then dynamic (62..) — or 0.
@ __hpack_find_exact HpackDynTable dyn s name s value → i {
    : i st ( hpack_static_find name value )
    ? > st 0 { ^ st } {}
    : ~ i k 0
    : i n ( vec_len [Header] . dyn entries )
    : *Header ep ( vec_data [Header] . dyn entries )
    ~ < k n {
        : Header h . ep k
        ? & != 0 ( nurl_str_eq ( string_data . h name ) name )
        != 0 ( nurl_str_eq ( string_data . h value ) value ) { ^ + ( hpack_static_table_size ) + k 1 } {}
        = k + k 1
    }
    ^ 0
}

// Combined HPACK index of the first entry with this name, or 0.
@ __hpack_find_name HpackDynTable dyn s name → i {
    : i st ( hpack_static_find_name name )
    ? > st 0 { ^ st } {}
    : ~ i k 0
    : i n ( vec_len [Header] . dyn entries )
    : *Header ep ( vec_data [Header] . dyn entries )
    ~ < k n {
        : Header h . ep k
        ? != 0 ( nurl_str_eq ( string_data . h name ) name ) { ^ + ( hpack_static_table_size ) + k 1 } {}
        = k + k 1
    }
    ^ 0
}
// The static table's names by length: the first index of each name
// that long, two letters an index (k = 26·(a - 'A') + (b - 'A')).
@ __hpk_by_len i n → s {
    ^ ?? n {
        3 → `AVCI`
        4 → `BHBIBLBMBTCH`
        5 → `AEAWBY`
        6 → `ATBGBJCC`
        7 → `ACAGAIBKBZCA`
        8 → `BNBQBU`
        10 → `ABCDCG`
        11 → `CB`
        12 → `BFBV`
        13 → `ASAXAYBEBPBS`
        14 → `APBC`
        15 → `AQAR`
        16 → `BABBBDCJ`
        17 → `BOCF`
        18 → `BW`
        19 → `AZBRBX`
        25 → `CE`
        27 → `AU`
        _ → ``
    }
}

// Every index of the name whose first entry is `k0`, the same way
// ("" for a name with one entry).
@ __hpk_same i k0 → s {
    ^ ?? k0 {
        2 → `ACAD`
        4 → `AEAF`
        6 → `AGAH`
        8 → `AIAJAKALAMANAO`
        _ → ``
    }
}

@ __hpk_at s list i k → i { ^ + * - ( nurl_str_get list * 2 k ) 65 26 - ( nurl_str_get list + * 2 k 1 ) 65 }

// The static table's first index with this name (1..61), or 0: the names
// as long as this one, compared — a few, never the table.
@ hpack_static_find_name s name → i {
    : s cands ( __hpk_by_len ( nurl_str_len name ) )
    : i nc / ( nurl_str_len cands ) 2
    : ~ i c 0
    ~ < c nc {
        : i k0 ( __hpk_at cands c )
        ? != 0 ( nurl_str_eq ( hpack_static_name k0 ) name ) { ^ k0 } {}
        = c + c 1
    }
    ^ 0
}

// The static table's index of an exact (name, value) match (1..61), or 0.
@ hpack_static_find s name s value → i {
    : i k0 ( hpack_static_find_name name )
    ? == k0 0 { ^ 0 } {}
    : s same ( __hpk_same k0 )
    : i ns / ( nurl_str_len same ) 2
    ? == ns 0 { ^ ? != 0 ( nurl_str_eq ( hpack_static_value k0 ) value ) k0 0 } {}
    : ~ i j 0
    ~ < j ns {
        : i k ( __hpk_at same j )
        ? != 0 ( nurl_str_eq ( hpack_static_value k ) value ) { ^ k } {}
        = j + j 1
    }
    ^ 0
}

@ hpack_encode_headers_dyn ( Vec Header ) headers inout HpackDynTable dyn i size_update → HpackEncoded {
    : i n ( vec_len [Header] headers )
    : ( Vec u ) out ( vec_with_cap [u] * + n 1 16 )
    ? >= size_update 0 { ( hpack_encode_int out 5 32 size_update ) } {}
    : *Header hp ( vec_data [Header] headers )
    : String lc ( string_with_cap 32 )
    : ~ i k 0
    ~ < k n {
        : Header h . hp k
        : s lc_name ( __hpack_lower_name_into lc ( string_data . h name ) )
        : s value ( string_data . h value )
        : i exact ( __hpack_find_exact dyn lc_name value )
        ? > exact 0 {
            ( hpack_encode_int out 7 128 exact )
        } {
            : i nidx ( __hpack_find_name dyn lc_name )
            : i esz + + ( nurl_str_len lc_name ) ( nurl_str_len value ) 32
            ? <= esz . dyn max_size {
                // Literal with Incremental Indexing (0x40, 6-bit prefix).
                ? > nidx 0 { ( hpack_encode_int out 6 64 nidx ) } {
                    ( vec_push [u] out # u 64 )
                    ( hpack_encode_string out lc_name )
                }
                ( hpack_encode_string out value )
                ( hpack_dyn_insert dyn lc_name value )
            } {
                // Literal without Indexing (0x00, 4-bit prefix).
                ? > nidx 0 { ( hpack_encode_int out 4 0 nidx ) } {
                    ( vec_push [u] out # u 0 )
                    ( hpack_encode_string out lc_name )
                }
                ( hpack_encode_string out value )
            }
        }
        = k + k 1
    }
    ^ @ HpackEncoded { out }
}

// ── Huffman decoder (RFC 7541 Appendix B) ────────────────────────────
//
// Brute-force per-symbol match. For each input position scan known
// codes by length (5..30 bits); first match wins because the codes are
// prefix-free. EOS (symbol 256) inside data is a protocol error.

// Decodes buf[from, from + length); a range outside the buffer is
// HpackTruncated.
@ _hpack_huffman_decode ( Vec u ) buf i from i length → !String HpackErr {
    : i n ( vec_len [u] buf )
    // unsigned: a negative from or length reads as huge (0 <= from <= n
    // once the first holds, so n - from is no wrap)
    ? | > # u64 from # u64 n > # u64 length # u64 - n from {
        ^ @ !String HpackErr { F HpackTruncated }
    } {}
    : ~ String out ( string_new )
    : ~ i bit_window 0
    : ~ i bits_avail 0
    : ~ i byte_off from
    : i end + from length
    : *u p ( vec_data [u] buf )
    : ~ b ok T
    : ~ b done F
    ~ & ok ! done {
        ~ & < bits_avail 24 < byte_off end {
            : i b # i . p byte_off
            = bit_window | bit_window << b - 24 bits_avail
            = bits_avail + bits_avail 8
            = byte_off + byte_off 1
        }
        ? <= bits_avail 0 {
            = done T
        } {
            : ~ b matched F
            : ~ i sym 0
            : ~ i used 0
            : ~ i probe_len 5
            ~ & ! matched <= probe_len bits_avail {
                ? > probe_len 30 { = probe_len 31 } {
                    : i probe_bits >> bit_window - 32 probe_len
                    : i found ( __hpack_huffman_sym_for_code probe_bits probe_len )
                    ? >= found 0 {
                        = sym found
                        = used probe_len
                        = matched T
                    } {}
                    = probe_len + probe_len 1
                }
            }
            ? matched {
                ? == sym 256 {
                    = ok F
                } {
                    ( string_push_char out sym )
                    // Mask to 32-bit window — left-shifting an i64 lets
                    // data bits escape past bit 31 and probe_bits then
                    // reads stale high bits. Keep the window aligned in
                    // the low 32.
                    = bit_window & << bit_window used 4294967295
                    = bits_avail - bits_avail used
                }
            } {
                ? >= bits_avail 8 {
                    = ok F
                } {
                    : i pad_mask << - ( __hpack_pow2 bits_avail ) 1 - 32 bits_avail
                    : i expected pad_mask
                    : i got & bit_window pad_mask
                    ? != got expected {
                        = ok F
                    } { = done T }
                }
            }
        }
    }
    ? ! ok {
        ^ @ !String HpackErr { F HpackBadHuffman }
    } {}
    ^ @ !String HpackErr { T out }
}

// Length-by-length sym lookup. Returns -1 on no match. NURL's `??`
// doesn't accept integer literals so each length-bucket unrolls into
// an if-else cascade. Tedious but deterministic.
@ __hpack_huffman_sym_for_code i code i len → i {
    ^ ?? len {
        5 → ( __hpack_huffman_l5 code )
        6 → ( __hpack_huffman_l6 code )
        7 → ( __hpack_huffman_l7 code )
        8 → ( __hpack_huffman_l8 code )
        10 → ( __hpack_huffman_l10 code )
        11 → ( __hpack_huffman_l11 code )
        12 → ( __hpack_huffman_l12 code )
        13 → ( __hpack_huffman_l13 code )
        14 → ( __hpack_huffman_l14 code )
        15 → ( __hpack_huffman_l15 code )
        19 → ( __hpack_huffman_l19 code )
        20 → ( __hpack_huffman_l20 code )
        21 → ( __hpack_huffman_l21 code )
        22 → ( __hpack_huffman_l22 code )
        23 → ( __hpack_huffman_l23 code )
        24 → ( __hpack_huffman_l24 code )
        25 → ( __hpack_huffman_l25 code )
        26 → ( __hpack_huffman_l26 code )
        27 → ( __hpack_huffman_l27 code )
        28 → ( __hpack_huffman_l28 code )
        30 → ( __hpack_huffman_l30 code )
        _ → -1
    }
}

// 5-bit codes: 10 symbols.
@ __hpack_huffman_l5 i c → i {
    ^ ?? c {
        0 → 48
        1 → 49
        2 → 50
        3 → 97
        4 → 99
        5 → 101
        6 → 105
        7 → 111
        8 → 115
        9 → 116
        _ → -1
    }
}

// 6-bit codes.
@ __hpack_huffman_l6 i c → i {
    ^ ?? c {
        20 → 32
        21 → 37
        22 → 45
        23 → 46
        24 → 47
        25 → 51
        26 → 52
        27 → 53
        28 → 54
        29 → 55
        30 → 56
        31 → 57
        32 → 61
        33 → 65
        34 → 95
        35 → 98
        36 → 100
        37 → 102
        38 → 103
        39 → 104
        40 → 108
        41 → 109
        42 → 110
        43 → 112
        44 → 114
        45 → 117
        _ → -1
    }
}

// 7-bit codes (32 entries: ':', uppercase letters except a few, jkqvwxyz).
@ __hpack_huffman_l7 i c → i {
    ^ ?? c {
        92 → 58
        93 → 66
        94 → 67
        95 → 68
        96 → 69
        97 → 70
        98 → 71
        99 → 72
        100 → 73
        101 → 74
        102 → 75
        103 → 76
        104 → 77
        105 → 78
        106 → 79
        107 → 80
        108 → 81
        109 → 82
        110 → 83
        111 → 84
        112 → 85
        113 → 86
        114 → 87
        115 → 89
        116 → 106
        117 → 107
        118 → 113
        119 → 118
        120 → 119
        121 → 120
        122 → 121
        123 → 122
        _ → -1
    }
}

// 8-bit codes.
@ __hpack_huffman_l8 i c → i {
    ^ ?? c {
        248 → 38
        249 → 42
        250 → 44
        251 → 59
        252 → 88
        253 → 90
        _ → -1
    }
}

// 10-bit codes.
@ __hpack_huffman_l10 i c → i {
    ^ ?? c {
        1016 → 33
        1017 → 34
        1018 → 40
        1019 → 41
        1020 → 63
        _ → -1
    }
}

// 11-bit codes.
@ __hpack_huffman_l11 i c → i {
    ^ ?? c {
        2042 → 39
        2043 → 43
        2044 → 124
        _ → -1
    }
}

// 12-bit codes.
@ __hpack_huffman_l12 i c → i {
    ^ ?? c {
        4090 → 35
        4091 → 62
        _ → -1
    }
}

// 13-bit codes.
@ __hpack_huffman_l13 i c → i {
    ^ ?? c {
        8184 → 0
        8185 → 36
        8186 → 64
        8187 → 91
        8188 → 93
        8189 → 126
        _ → -1
    }
}

// 14-bit codes.
@ __hpack_huffman_l14 i c → i {
    ^ ?? c {
        16380 → 94
        16381 → 125
        _ → -1
    }
}

// 15-bit codes.
@ __hpack_huffman_l15 i c → i {
    ^ ?? c {
        32764 → 60
        32765 → 96
        32766 → 123
        _ → -1
    }
}

// 19-bit codes.
@ __hpack_huffman_l19 i c → i {
    ^ ?? c {
        524272 → 92
        524273 → 195
        524274 → 208
        _ → -1
    }
}

// 20-bit codes.
@ __hpack_huffman_l20 i c → i {
    ^ ?? c {
        1048550 → 128
        1048551 → 130
        1048552 → 131
        1048553 → 162
        1048554 → 184
        1048555 → 194
        1048556 → 224
        1048557 → 226
        _ → -1
    }
}

// 21-bit codes.
@ __hpack_huffman_l21 i c → i {
    ^ ?? c {
        2097116 → 153
        2097117 → 161
        2097118 → 167
        2097119 → 172
        2097120 → 176
        2097121 → 177
        2097122 → 179
        2097123 → 209
        2097124 → 216
        2097125 → 217
        2097126 → 227
        2097127 → 229
        2097128 → 230
        _ → -1
    }
}

// 22-bit codes (26 entries).
@ __hpack_huffman_l22 i c → i {
    ^ ?? c {
        4194258 → 129
        4194259 → 132
        4194260 → 133
        4194261 → 134
        4194262 → 136
        4194263 → 146
        4194264 → 154
        4194265 → 156
        4194266 → 160
        4194267 → 163
        4194268 → 164
        4194269 → 169
        4194270 → 170
        4194271 → 173
        4194272 → 178
        4194273 → 181
        4194274 → 185
        4194275 → 186
        4194276 → 187
        4194277 → 189
        4194278 → 190
        4194279 → 196
        4194280 → 198
        4194281 → 228
        4194282 → 232
        4194283 → 233
        _ → -1
    }
}

// 23-bit codes (29 entries).
@ __hpack_huffman_l23 i c → i {
    ^ ?? c {
        8388568 → 1
        8388569 → 135
        8388570 → 137
        8388571 → 138
        8388572 → 139
        8388573 → 140
        8388574 → 141
        8388575 → 143
        8388576 → 147
        8388577 → 149
        8388578 → 150
        8388579 → 151
        8388580 → 152
        8388581 → 155
        8388582 → 157
        8388583 → 158
        8388584 → 165
        8388585 → 166
        8388586 → 168
        8388587 → 174
        8388588 → 175
        8388589 → 180
        8388590 → 182
        8388591 → 183
        8388592 → 188
        8388593 → 191
        8388594 → 197
        8388595 → 231
        8388596 → 239
        _ → -1
    }
}

// 24-bit codes.
@ __hpack_huffman_l24 i c → i {
    ^ ?? c {
        16777194 → 9
        16777195 → 142
        16777196 → 144
        16777197 → 145
        16777198 → 148
        16777199 → 159
        16777200 → 171
        16777201 → 206
        16777202 → 215
        16777203 → 225
        16777204 → 236
        16777205 → 237
        _ → -1
    }
}

// 25-bit codes.
@ __hpack_huffman_l25 i c → i {
    ^ ?? c {
        33554412 → 199
        33554413 → 207
        33554414 → 234
        33554415 → 235
        _ → -1
    }
}

// 26-bit codes.
@ __hpack_huffman_l26 i c → i {
    ^ ?? c {
        67108832 → 192
        67108833 → 193
        67108834 → 200
        67108835 → 201
        67108836 → 202
        67108837 → 205
        67108838 → 210
        67108839 → 213
        67108840 → 218
        67108841 → 219
        67108842 → 238
        67108843 → 240
        67108844 → 242
        67108845 → 243
        67108846 → 255
        _ → -1
    }
}

// 27-bit codes.
@ __hpack_huffman_l27 i c → i {
    ^ ?? c {
        134217694 → 203
        134217695 → 204
        134217696 → 211
        134217697 → 212
        134217698 → 214
        134217699 → 221
        134217700 → 222
        134217701 → 223
        134217702 → 241
        134217703 → 244
        134217704 → 245
        134217705 → 246
        134217706 → 247
        134217707 → 248
        134217708 → 250
        134217709 → 251
        134217710 → 252
        134217711 → 253
        134217712 → 254
        _ → -1
    }
}

// 28-bit codes (29 entries — control-character escapes).
@ __hpack_huffman_l28 i c → i {
    ^ ?? c {
        268435426 → 2
        268435427 → 3
        268435428 → 4
        268435429 → 5
        268435430 → 6
        268435431 → 7
        268435432 → 8
        268435433 → 11
        268435434 → 12
        268435435 → 14
        268435436 → 15
        268435437 → 16
        268435438 → 17
        268435439 → 18
        268435440 → 19
        268435441 → 20
        268435442 → 21
        268435443 → 23
        268435444 → 24
        268435445 → 25
        268435446 → 26
        268435447 → 27
        268435448 → 28
        268435449 → 29
        268435450 → 30
        268435451 → 31
        268435452 → 127
        268435453 → 220
        268435454 → 249
        _ → -1
    }
}

// 30-bit codes: \n, \r, DEL, EOS.
@ __hpack_huffman_l30 i c → i {
    ^ ?? c {
        1073741820 → 10
        1073741821 → 13
        1073741822 → 22
        1073741823 → 256
        _ → -1
    }
}
