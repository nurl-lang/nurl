// stdlib/ext/http_range.nu — byte-range requests (RFC 9110 §14, §13.1.5).
//
// A server's half of `Range`: reads the field value, decides what to
// answer, and writes the framing a partial response needs. It is pure
// (bytes in, verdict and bytes out), so the same code serves a server
// that answers from views of a request head in place (packages/nproxy)
// and one with owned header Strings (ext/http_static.nu), over any
// version of HTTP.
//
//   ( range_eval v size max_ranges out )        → i
//       v: the Range value. size: the selected representation's length.
//       max_ranges: the most range-specs taken (nginx's max_ranges; a
//       longer list is ignored, so the whole representation goes).
//       out: cleared, then filled with the ranges to send (start, len).
//       Answers:
//         range_whole          200: ignore Range (another unit, a syntax
//                              error, too many specs, an empty representation)
//         range_partial        206: one range in `out` (single part), or
//                              several (multipart/byteranges)
//         range_unsatisfiable  416: `Content-Range: bytes */size`
//   ( range_if_range_ok v etag last_modified lm_strong ) → b
//       If-Range (§13.1.5): T when the ranges may be served. An entity-tag
//       must equal `etag` (quotes included) strongly; a date must be
//       exactly the Last-Modified value that a 200 would carry, and only
//       when that date is a strong validator (`lm_strong`: at least a
//       second older than the response's Date, §8.8.2.2). Anything else
//       is F: the whole representation goes.
//   ( range_content_range out start len size )  → v   `bytes first-last/size`
//   ( range_content_range_unsat out size )      → v   `bytes */size`
//   ( range_part_head out boundary ctype r size ) → v
//       one part's delimiter and fields: CRLF `--`boundary CRLF
//       Content-Type CRLF Content-Range CRLF CRLF
//   ( range_multipart_end out boundary )        → v   CRLF `--`boundary`--` CRLF
//   ( range_multipart_length rs boundary_len ctype_len size ) → i
//       the exact length of the multipart body: its Content-Length
//
// Parsing follows the grammar, nothing looser: `bytes` in any case,
// `=` right after it, then a list of `first-[last]` / `-suffix` specs.
// Optional whitespace and empty elements are allowed around commas
// (§5.6.1). A spec whose last is before its first, or a number with no
// digits, makes the whole field invalid, and an invalid field is
// ignored (§14.2). Numbers saturate instead of wrapping, so
// `bytes=0-99999999999999999999` reads as "to the end".
//
// Several ranges come back in the order they were asked for (§14.6),
// unless two of them overlap or lie closer than one part's framing
// (`__rg_gap`). Then they are sorted and coalesced, which §14.6 allows
// whatever their order. Overlapping specs therefore cannot multiply the
// bytes sent (`bytes=0-,0-,0-` is the representation once).
//
// Nothing here allocates: `out` is the caller's, reused across
// requests, and holds at most `max_ranges` entries.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`

// One range to send: `len` bytes from `start`, both inside the
// representation.
: ByteRange { i start i len }

@ range_whole → i { ^ 0 }

@ range_partial → i { ^ 1 }

@ range_unsatisfiable → i { ^ 2 }

// What sending one more part costs, roughly (a delimiter and two
// fields): ranges closer than this are sent as one.
@ __rg_gap → i { ^ 80 }

// Past this a number is "very large": far beyond any file, and small
// enough that len + 1 never overflows.
@ __rg_big → i { ^ 4611686018427387904 }

@ __rg_ows i c → b { ^ | == c 32 == c 9 }

@ __rg_digit i c → b { ^ & >= c 48 <= c 57 }

// The value of the digits at `k` in v[..e), saturated at __rg_big
// (__rg_digits_end says where they end).
@ __rg_num ( Slice u ) v i k i e → i {
    : ~ i x 0
    : ~ i p k
    ~ & < p e ( __rg_digit ( slice_byte v p ) ) {
        ? < x 461168601842738790 { = x + * x 10 - ( slice_byte v p ) 48 } { = x ( __rg_big ) }
        = p + p 1
    }
    ^ ? > x ( __rg_big ) ( __rg_big ) x
}

@ __rg_digits_end ( Slice u ) v i k i e → i {
    : ~ i p k
    ~ & < p e ( __rg_digit ( slice_byte v p ) ) { = p + p 1 }
    ^ p
}

// Is the number in v[a0..a1) smaller than the one in v[b0..b1)? Both
// are digits, maybe with leading zeros, of any length.
@ __rg_digits_less ( Slice u ) v i a0 i a1 i b0 i b1 → b {
    : ~ i a a0
    : ~ i b b0
    ~ & < a - a1 1 == ( slice_byte v a ) 48 { = a + a 1 }
    ~ & < b - b1 1 == ( slice_byte v b ) 48 { = b + b 1 }
    ? != - a1 a - b1 b { ^ < - a1 a - b1 b } {}
    ~ < a a1 {
        : i x ( slice_byte v a )
        : i y ( slice_byte v b )
        ? != x y { ^ < x y } {}
        = a + a 1
        = b + b 1
    }
    ^ F
}

// `bytes` (any case) then `=`, at the start of v: where the set begins,
// or -1.
@ __rg_unit ( Slice u ) v → i {
    : i n ( slice_len [u] v )
    ? < n 6 { ^ -1 } {}
    : s lit `bytes`
    : ~ i k 0
    ~ < k 5 {
        ? != | ( slice_byte v k ) 32 ( nurl_str_at lit 5 k ) { ^ -1 } {}
        = k + k 1
    }
    ? != ( slice_byte v 5 ) 61 { ^ -1 } {}
    ^ 6
}

// Do ranges a and b overlap, or lie within one part's framing of each
// other?
@ __rg_near ByteRange a ByteRange b → b {
    : i ae + . a start . a len
    : i be + . b start . b len
    ^ & <= . a start + be ( __rg_gap ) <= . b start + ae ( __rg_gap )
}

// Sort `out` by start (insertion sort: at most max_ranges entries) and
// merge every pair that is near.
@ __rg_coalesce ( Vec ByteRange ) out → v {
    : i n ( vec_len [ByteRange] out )
    : ~ i k 1
    ~ < k n {
        : ByteRange x ( vec_at [ByteRange] out k )
        : ~ i j k
        ~ & > j 0 > . ( vec_at [ByteRange] out - j 1 ) start . x start {
            ( vec_put [ByteRange] out j ( vec_at [ByteRange] out - j 1 ) )
            = j - j 1
        }
        ( vec_put [ByteRange] out j x )
        = k + k 1
    }
    : ~ i w 0
    : ~ i r 1
    ~ < r n {
        : ByteRange cur ( vec_at [ByteRange] out w )
        : ByteRange nx ( vec_at [ByteRange] out r )
        : i ce + . cur start . cur len
        ? <= . nx start + ce ( __rg_gap ) {
            : i ne + . nx start . nx len
            : i end ? > ne ce ne ce
            ( vec_put [ByteRange] out w @ ByteRange { . cur start - end . cur start } )
        } {
            = w + w 1
            ( vec_put [ByteRange] out w nx )
        }
        = r + r 1
    }
    ( vec_truncate [ByteRange] out + w 1 )
}

@ range_eval ( Slice u ) v i size i max_ranges ( Vec ByteRange ) out → i {
    ( vec_clear [ByteRange] out )
    // (an empty representation has no byte to range over: §14.1.2
    // allows only a suffix range then, and §14.2 lets a server ignore
    // Range; the whole, empty, representation goes)
    ? <= size 0 { ^ ( range_whole ) } {}
    : i e ( slice_len [u] v )
    : i set ( __rg_unit v )
    ? < set 0 { ^ ( range_whole ) } {}
    : ~ i k set
    : ~ i specs 0
    : ~ b any_sat F
    ~ T {
        // OWS, empty elements, commas
        ~ & < k e | ( __rg_ows ( slice_byte v k ) ) == ( slice_byte v k ) 44 { = k + k 1 }
        ? >= k e { break } {}
        = specs + specs 1
        ? > specs max_ranges {
            ( vec_clear [ByteRange] out )
            ^ ( range_whole )
        } {}
        : i c ( slice_byte v k )
        ? == c 45 {
            // -suffix
            : i ds + k 1
            : i de ( __rg_digits_end v ds e )
            ? == de ds { ( vec_clear [ByteRange] out ) ^ ( range_whole ) } {}
            : i n ( __rg_num v ds e )
            ? > n 0 {
                : i take ? > n size size n
                ( vec_push [ByteRange] out @ ByteRange { - size take take } )
                = any_sat T
            } {}
            = k de
        } {
            : i fe ( __rg_digits_end v k e )
            ? | == fe k | >= fe e != ( slice_byte v fe ) 45 { ( vec_clear [ByteRange] out ) ^ ( range_whole ) } {}
            : i first ( __rg_num v k e )
            : i ls + fe 1
            : i le ( __rg_digits_end v ls e )
            : ~ i last -1
            ? > le ls {
                = last ( __rg_num v ls e )
                // (two saturated numbers are told apart by their digits)
                ? | < last first & == last ( __rg_big ) & == first ( __rg_big ) ( __rg_digits_less v ls le k fe ) { ( vec_clear [ByteRange] out ) ^ ( range_whole ) } {}
            } {}
            ? < first size {
                : i top ? | < last 0 >= last size - size 1 last
                ( vec_push [ByteRange] out @ ByteRange { first + - top first 1 } )
                = any_sat T
            } {}
            = k le
        }
        // what may follow a spec: OWS, then a comma or the end
        ~ & < k e ( __rg_ows ( slice_byte v k ) ) { = k + k 1 }
        ? & < k e != ( slice_byte v k ) 44 { ( vec_clear [ByteRange] out ) ^ ( range_whole ) } {}
    }
    ? == specs 0 { ^ ( range_whole ) } {}
    ? ! any_sat { ^ ( range_unsatisfiable ) } {}
    : i n ( vec_len [ByteRange] out )
    ? > n 1 {
        // order kept unless some pair is near (then sorted and merged)
        : ~ b near F
        : ~ i a 0
        ~ & ! near < a n {
            : ~ i b + a 1
            ~ & ! near < b n {
                ? ( __rg_near ( vec_at [ByteRange] out a ) ( vec_at [ByteRange] out b ) ) { = near T } {}
                = b + b 1
            }
            = a + a 1
        }
        ? near { ( __rg_coalesce out ) } {}
    } {}
    ^ ( range_partial )
}

// ── If-Range ───────────────────────────────────────────────────────

@ range_if_range_ok ( Slice u ) v ( Slice u ) etag ( Slice u ) last_modified b lm_strong → b {
    : ~ i p 0
    : ~ i e ( slice_len [u] v )
    ~ & < p e ( __rg_ows ( slice_byte v p ) ) { = p + p 1 }
    ~ & > e p ( __rg_ows ( slice_byte v - e 1 ) ) { = e - e 1 }
    ? == e p { ^ F } {}
    : ( Slice u ) w ( slice_window [u] v p - e p )
    : i c ( slice_byte w 0 )
    // an entity-tag: compared strongly (a weak one, `W/"…"`, never matches)
    ? == c 34 { ^ & > ( slice_len [u] etag ) 0 ( slice_bytes_eq w etag ) } {}
    ? & == c 87 & > ( slice_len [u] w ) 1 == ( slice_byte w 1 ) 47 { ^ F } {}
    // an HTTP-date: exactly the Last-Modified a 200 would carry
    ^ & & lm_strong > ( slice_len [u] last_modified ) 0 ( slice_bytes_eq w last_modified )
}

// ── framing ────────────────────────────────────────────────────────

@ __rg_ndigits i x → i {
    : ~ i n 1
    : ~ i y x
    ~ >= y 10 { = y / y 10 = n + n 1 }
    ^ n
}

@ range_content_range ( Vec u ) out i start i len i size → v {
    ( bytes_extend_str out `bytes ` )
    ( bytes_push_int out start )
    ( vec_push [u] out 45 )
    ( bytes_push_int out - + start len 1 )
    ( vec_push [u] out 47 )
    ( bytes_push_int out size )
}

@ range_content_range_unsat ( Vec u ) out i size → v {
    ( bytes_extend_str out `bytes */` )
    ( bytes_push_int out size )
}

@ range_part_head ( Vec u ) out ( Slice u ) boundary s ctype ByteRange r i size → v {
    ( bytes_extend_str out `\r\n--` )
    ( bytes_extend_slice out boundary )
    ( bytes_extend_str out `\r\nContent-Type: ` )
    ( bytes_extend_str out ctype )
    ( bytes_extend_str out `\r\nContent-Range: ` )
    ( range_content_range out . r start . r len size )
    ( bytes_extend_str out `\r\n\r\n` )
}

@ range_multipart_end ( Vec u ) out ( Slice u ) boundary → v {
    ( bytes_extend_str out `\r\n--` )
    ( bytes_extend_slice out boundary )
    ( bytes_extend_str out `--\r\n` )
}

// The bytes range_part_head writes for each part, plus the parts
// themselves, plus range_multipart_end's.
@ range_multipart_length ( Vec ByteRange ) rs i boundary_len i ctype_len i size → i {
    : i n ( vec_len [ByteRange] rs )
    : i sd ( __rg_ndigits size )
    // "\r\n--" B "\r\nContent-Type: " T "\r\nContent-Range: bytes " a "-" b "/" S "\r\n\r\n"
    : i fixed + + + + 4 boundary_len 16 ctype_len + 23 + 2 + sd 4
    : ~ i total + + 4 boundary_len 4
    : ~ i k 0
    ~ < k n {
        : ByteRange r ( vec_at [ByteRange] rs k )
        = total + + + total fixed + ( __rg_ndigits . r start ) ( __rg_ndigits - + . r start . r len 1 ) . r len
        = k + k 1
    }
    ^ total
}
