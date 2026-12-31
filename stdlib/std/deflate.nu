// stdlib/std/deflate.nu — pure-NURL DEFLATE (RFC 1951) codec + the
// CRC-32 / Adler-32 checksums used by gzip (RFC 1952) and zlib (RFC 1950).
//
// No libz. The decoder is std/inflate.nu, the encoder std/deflate_encode.nu;
// here are the calls to use. Any inflater reads what the encoder writes, zlib's
// included. The gzip/zlib framing wrappers live in stdlib/ext/compress.nu over
// this core.
//
// Surface:
//   ( inflate ( Vec u ) src )            → !( Vec u ) DeflateErr   raw DEFLATE → bytes
//   ( deflate ( Vec u ) src )            → ( Vec u )               bytes → raw DEFLATE
//   ( deflate_at ( Vec u ) src i level )  → ( Vec u )              …at a level, 0 to 9
//
//   …and in pieces, for what is larger than memory: some MB are held, whatever
//   goes through. Each call puts what is ready on the end of `out`.
//   : ~ Deflater z ( deflate_init level )     ( deflate_update z data out )  ( deflate_final z out )
//   : ~ Inflater z ( inflate_init max_out )   ( inflate_update z data out )  ( inflate_final z out )
//
//   ( crc32   ( Vec u ) data )           → i                       RFC 1952 CRC-32
//   ( crc32_update i crc ( Vec u ) data ) → i                      incremental
//   ( adler32 ( Vec u ) data )           → i                       RFC 1950 Adler-32

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/crc.nu`
$ `stdlib/std/inflate.nu`
$ `stdlib/std/deflate_encode.nu`

@ deflate_err_name DeflateErr e → s {
    ^ ?? e {
        DeflateBadBlock → `DeflateBadBlock`
        DeflateBadCode → `DeflateBadCode`
        DeflateBadLength → `DeflateBadLength`
        DeflateBadDist → `DeflateBadDist`
        DeflateTruncated → `DeflateTruncated`
        DeflateOther → `DeflateOther`
        DeflateLimit → `DeflateLimit`
    }
}

// ── checksums ───────────────────────────────────────────────────────

// CRC-32 (IEEE, reflected, polynomial 0xEDB88320) over std/crc.nu.
@ __crc32_poly → CrcPoly {
    ^ @ CrcPoly {
        0x1e88ef372 0x14a7fe880 0x154442bd4 0x1c6e41596 0x1751997d0 0x0ccaa009e
        0x163cd6124 0x1f7011641 0x1db710641
    }
}

// The word table, built once per process and shared (publish-once slot 7,
// the registry is in stdlib/std/tls_server.nu). The winner lives for the
// rest of the program.
@ __crc32_tab → ( Vec u32 ) {
    : ~ i w ( once_published 7 )
    ? == w 0 { = w ( vec_publish_once [u32] 7 ( crc_table 3988292384 ) ) } {}
    ^ # ( Vec u32 ) w
}

@ crc32_update i crc0 ( Vec u ) data → i { ^ ( crc32_update_slice crc0 ( slice_from_vec [u] data ) ) }

// The same over a byte view (a page in a buffer pool, a window of a
// larger buffer), with nothing copied. A short input (a gzip header, an
// 8-byte trailer) goes bit by bit and touches no table.
@ crc32_update_slice i crc0 ( Slice u ) data → i {
    : i n ( slice_len [u] data )
    : ~ i crc ^^ & crc0 4294967295 4294967295
    ? >= n 16 {
        : ( Vec u32 ) tab ( __crc32_tab )
        ^ ^^ ( crc_run data crc ( __crc32_poly ) ( slice_from_vec [u32] tab ) ) 4294967295
    } {}
    : ~ i k 0
    ~ < k n {
        = crc ^^ crc # i ( slice_at [u] data k )
        : ~ i bit 0
        ~ < bit 8 {
            = crc ^^ >> crc 1 & 3988292384 - 0 & crc 1  // -(crc & 1): all ones when the low bit is set
            = bit + bit 1
        }
        = k + k 1
    }
    ^ ^^ crc 4294967295
}

@ crc32_slice ( Slice u ) data → i { ^ ( crc32_update_slice 0 data ) }

@ crc32 ( Vec u ) data → i {
    ^ ( crc32_update 0 data )
}

// ── reusable CRC-32 context ─────────────────────────────────────────
//
// Kept for its callers: a context once carried the byte table a caller
// checksumming thousands of blocks did not want rebuilt per call. The
// table is process-wide (__crc32_tab), so a context holds nothing
// a call needs and an update is crc32_update.
//
// The table goes with `c` (a struct holding a Vec, dropped by its owner).

: Crc32 { ( Vec i ) tbl }

@ crc32_ctx → Crc32 { ^ @ Crc32 { ( vec_new [i] ) } }

@ crc32_ctx_update Crc32 c i crc0 ( Vec u ) data → i {
    ^ ( crc32_update crc0 data )
}

@ crc32_ctx_hash Crc32 c ( Vec u ) data → i {
    ^ ( crc32_ctx_update c 0 data )
}

// Adler-32 (RFC 1950 §8.2). The two sums are reduced mod 65521 once per
// MiB rather than once per byte: from below 65521, a MiB of 255s takes b
// to at most 65520·(2^20 + 1) + 255·2^20·(2^20 + 1)/2 < 2^48, nowhere near
// an i64's 2^63 — so the inner loop is two adds a byte.
@ adler32 ( Vec u ) data → i {
    : ~ i a 1
    : ~ i b 0
    : i n ( vec_len [u] data )
    : ~ i off 0
    ~ < off n {
        : i end ? < - n off 1048576 n + off 1048576
        : ~ i i off
        ~ < i end {
            = a + a # i ( vec_at [u] data i )
            = b + b a
            = i + i 1
        }
        = a % a 65521
        = b % b 65521
        = off end
    }
    ^ | << b 16 a
}

// ── inflate ─────────────────────────────────────────────────────────

// Inflate a complete raw DEFLATE stream into bytes.
@ inflate ( Vec u ) src → !( Vec u ) DeflateErr {
    ^ ( inflate_max src 0 )
}

// A decoded prefix owns its bytes; consumed includes the final partially
// used byte. Framing codecs use it to locate their trailer and next member.
: Inflated { ( Vec u ) bytes i consumed }

// Prefix decoder with exact internal cap (-1 = unlimited) and window bound.
@ _inflate_prefix_window ( Vec u ) src i start i max_out i window → !Inflated DeflateErr {
    ? | < start 0 > start ( vec_len [u] src ) {
        ^ @ !Inflated DeflateErr { F DeflateBadLength }
    } {}
    : ( Slice u ) data ( slice_window [u] ( slice_from_vec [u] src ) start - ( vec_len [u] src ) start )
    // (A guess at the output: text comes to three or four times its input.)
    : ~ Infl s ( _infl_new * 4 ( slice_len [u] data ) max_out window ( slice_empty [u] ) )
    ( _infl_run s data F )
    ? != . s err 0 { ^ @ !Inflated DeflateErr { F ( _infl_err . s err ) } } {}
    // Whole bytes still in the bit buffer were read ahead, not consumed.
    : i consumed - . s pos >> . s cnt 3
    ^ @ !Inflated DeflateErr { T @ Inflated { ( _infl_bytes s ) consumed } }
}

// Decode one stream from src[start..], leaving trailers to the caller.
// Public caps use 0 = unlimited. DeflateLimit distinguishes output limits
// from malformed block lengths (DeflateBadLength).
@ inflate_prefix_max ( Vec u ) src i start i max_out → !Inflated DeflateErr {
    ^ ( _inflate_prefix_window src start ? > max_out 0 max_out -1 32768 )
}

@ inflate_max ( Vec u ) src i max_out → !( Vec u ) DeflateErr {
    ?? ( inflate_prefix_max src 0 max_out ) {
        F error → ^ @ !( Vec u ) DeflateErr { F error }
        T decoded → {
            ? != . decoded consumed ( vec_len [u] src ) {
                ^ @ !( Vec u ) DeflateErr { F DeflateBadLength }
            } {}
            ^ @ !( Vec u ) DeflateErr { T . decoded bytes }
        }
    }
}

// Streaming inflate for permessage-deflate (RFC 7692) context-takeover:
// decode `input` (a sync-flush-terminated block) with `history` as the
// LZ77 window, appending decoded bytes onto `history` in place. Returns a
// fresh Vec of just the newly-decoded suffix. `history` is trimmed to the
// last 32 KiB (the maximum back-reference distance) so a long-lived
// connection stays bounded. max_out (>0) caps the per-message output.
@ inflate_stream ( Vec u ) history ( Vec u ) input i max_out → !( Vec u ) DeflateErr {
    // (max_out + 1 at least: a message past the cap is told apart from one
    // that ends there by its last byte.)
    : ~ Infl s ( _infl_new * 4 ( vec_len [u] input ) ? > max_out 0 max_out -1 32768 ( slice_from_vec [u] history ) )
    ( _infl_run s ( slice_from_vec [u] input ) T )
    ? != . s err 0 { ^ @ !( Vec u ) DeflateErr { F ( _infl_err . s err ) } } {}
    // The new window: the last 32 KiB of what the old one and the message made.
    : i keep ? < . s at 32768 . s at 32768
    ( vec_clear [u] history )
    ( bytes_extend_slice history ( slice_window [u] ( slice_from_vec [u] . s out ) - . s at keep keep ) )
    ^ @ !( Vec u ) DeflateErr { T ( _infl_bytes s ) }
}

// ── deflate ─────────────────────────────────────────────────────────

// Compress bytes into a complete raw DEFLATE stream.
@ deflate ( Vec u ) src → ( Vec u ) { ^ ( deflate_at src 6 ) }

// …at a level: 0 stores, 1 and 2 are the fast ones, 6 is what `deflate`
// takes, 9 the smallest; what is outside is taken as the nearest.
@ deflate_at ( Vec u ) src i level → ( Vec u ) {
    : ~ Defl d ( _defl_new ( vec_len [u] src ) )
    ( _defl_run d ( slice_from_vec [u] src ) 0 level T )
    ^ ( _defl_bytes d )
}

// Compress `msg` as non-final blocks followed by a sync-flush
// (empty stored block) — the shape RFC 7692 permessage-deflate expects;
// output ends with the 00 00 FF FF marker. `dict` is the preceding
// uncompressed window (context takeover): pass an empty Vec for an
// independent per-message window.
@ deflate_block_dict ( Vec u ) dict ( Vec u ) msg → ( Vec u ) {
    : i before ( vec_len [u] dict )
    : ~ Defl d ( _defl_new ( vec_len [u] msg ) )
    ? == before 0 { ( _defl_run d ( slice_from_vec [u] msg ) 0 6 F ) } {
        : ( Vec u ) all ( vec_with_cap [u] + before ( vec_len [u] msg ) )
        ( bytes_extend_bytes all dict )
        ( bytes_extend_bytes all msg )
        ( _defl_run d ( slice_from_vec [u] all ) before 6 F )
    }
    ( _defl_sync d )
    ^ ( _defl_bytes d )
}

@ deflate_block ( Vec u ) src → ( Vec u ) { ^ ( deflate_block_dict ( vec_new [u] ) src ) }

// ── In pieces ───────────────────────────────────────────────────────

// So many bytes are compressed at a time. Each time costs the 32 KB before
// them again, which a match may reach back to.
: i DEFLATE_PIECE 1048576

// A raw DEFLATE stream being written.
: Deflater {
    Defl d
    i level
    ( Vec u ) held  // what may be reached back to, and from `start` on what is not compressed yet
    i start
}

@ deflate_init i level → Deflater { ^ @ Deflater { ( _defl_new DEFLATE_PIECE ) level ( vec_new [u] ) 0 } }

// The input goes on with `data`; what is ready of the stream goes on the end
// of `out`.
@ deflate_update inout Deflater z ( Vec u ) data ( Vec u ) out → v {
    : ( Slice u ) all ( slice_from_vec [u] data )
    : i n ( slice_len [u] all )
    : ~ i at 0
    ~ < at n {
        : i room - DEFLATE_PIECE - ( vec_len [u] . z held ) . z start
        : i take ? < - n at room - n at room
        ( bytes_extend_slice . z held ( slice_window [u] all at take ) )
        = at + at take
        ? == take room { ( __deflate_piece z out ) } {}
    }
}

// The input has ended: the rest of the stream.
@ deflate_final inout Deflater z ( Vec u ) out → v {
    ( _defl_run . z d ( slice_from_vec [u] . z held ) . z start . z level T )
    ( _defl_pad . z d )
    ( _defl_drain . z d out )
}

@ __deflate_piece inout Deflater z ( Vec u ) out → v {
    ( _defl_run . z d ( slice_from_vec [u] . z held ) . z start . z level F )
    ( _defl_drain . z d out )
    : i n ( vec_len [u] . z held )
    : i keep ? < n 32768 n 32768
    ( bytes_drop_front . z held - n keep )
    = . z start keep
}

// A raw DEFLATE stream being read. It holds the last INFL_KEEP bytes and up to a
// DEFLATE_PIECE of what is being produced, however long a block is.
: Inflater {
    Infl s
    InflWork w
    ( Vec u ) held  // the input from `s.pos` on
    b ended  // the last block is read
}

// `max_out` bytes at the most are produced (0: any number).
@ inflate_init i max_out → Inflater { ^ ( _inflate_new ? > max_out 0 max_out -1 ) }

// …`limit` as it is: 0 is no byte at all, -1 any number.
@ _inflate_new i limit → Inflater {
    : ~ Infl s ( _infl_new INFL_CHUNK limit 32768 ( slice_empty [u] ) )
    = . s pause DEFLATE_PIECE
    ^ @ Inflater { s ( _infl_work ) ( vec_new [u] ) F }
}

// `z`, whose stream has come to its end, for another one, in the memory it has:
// that is 64 KB to clear, and a member of a gzip stream may be 20 bytes long.
@ _inflate_restart inout Inflater z i limit → v {
    = . . z s pos 0
    = . . z s bits 0
    = . . z s cnt 0
    = . . z s at 0
    = . . z s base 0
    = . . z s limit limit
    ( vec_clear [u] . z held )
    = . z ended F
}

// Whether the stream has come to its end. What was handed over beyond it is
// what inflate_rest gives.
@ inflate_ended Inflater z → b { ^ . z ended }

// The stream goes on with `data`; what is ready of the bytes it stands for goes
// on the end of `out`.
@ inflate_update inout Inflater z ( Vec u ) data ( Vec u ) out → !v DeflateErr { ^ ( _inflate_more z ( slice_from_vec [u] data ) out ) }

@ _inflate_more inout Inflater z ( Slice u ) data ( Vec u ) out → !v DeflateErr {
    ( bytes_extend_slice . z held data )
    ^ ( __inflate_blocks z F out )
}

// The input has ended: the rest of the bytes, or DeflateTruncated where the
// stream has not come to its end.
@ inflate_final inout Inflater z ( Vec u ) out → !v DeflateErr { ^ ( __inflate_blocks z T out ) }

// How many bytes of the input lie behind the end of the stream.
@ _inflate_rest_len Inflater z → i { ^ + - ( vec_len [u] . z held ) . . z s pos >> . . z s cnt 3 }

// The input behind the end of the stream, which leaves `z`.
@ inflate_rest inout Inflater z → ( Vec u ) {
    : i left ( _inflate_rest_len z )
    : ( Vec u ) rest ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] . z held ) - ( vec_len [u] . z held ) left left ) )
    ( vec_clear [u] . z held )
    = . . z s pos 0
    = . . z s bits 0
    = . . z s cnt 0
    ^ rest
}

@ __inflate_blocks inout Inflater z b final ( Vec u ) out → !v DeflateErr {
    // (An error stays one.)
    ? != . . z s err 0 { ^ @ !v DeflateErr { F ( _infl_err . . z s err ) } } {}
    = . . z s more ! final
    : ~ b waits F
    ~ & ! . z ended ! waits {
        : i from . . z s at
        : i now ( _infl_on . z s ( slice_from_vec [u] . z held ) . z w )
        = waits == now INFL_WAITS
        = . z ended & == now INFL_DONE == . . z s err 0
        : i at . . z s at
        ( bytes_extend_slice out ( slice_window [u] ( slice_from_vec [u] . . z s out ) from - at from ) )
        ? != . . z s err 0 { ^ @ !v DeflateErr { F ( _infl_err . . z s err ) } } {}
        ? >= at DEFLATE_PIECE { ( __inflate_shift z ) } {}
    }
    // The input that is used up goes. (Whole bytes in the bit buffer were read
    // ahead: what is behind the stream's end may begin with them.)
    : i ahead >> . . z s cnt 3
    ( bytes_drop_front . z held - . . z s pos ahead )
    = . . z s pos ahead
    ^ @ !v DeflateErr { T 0 }
}

// Of the bytes produced, only the last 32 KB can still be reached back to; the
// fast loop wants INFL_KEEP of them there.
@ __inflate_shift inout Inflater z → v {
    : i drop - . . z s at INFL_KEEP
    ( slice_move [u] ( slice_from_vec [u] . . z s out ) drop 0 INFL_KEEP )
    = . . z s at INFL_KEEP
    = . . z s base - . . z s base drop
}
