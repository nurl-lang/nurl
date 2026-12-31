// stdlib/ext/compress.nu — zlib, gzip and Zstandard framing, in one
// place and with nothing underneath.
//
// Every codec here is pure NURL: DEFLATE from `std/deflate.nu` and
// Zstandard from `std/zstd.nu`. There is no libz, no libzstd, no
// runtime.c bridge and no build-time sentinel — this module compiles
// and runs anywhere the compiler does, including a freestanding target,
// a unikernel, and wasm. (It did not always: the `zstd_*` calls were an
// `& `zstd` @ ...` FFI, and because an FFI declaration is checked
// against a build-time sentinel, a machine without libzstd-dev could
// not compile this file AT ALL — not even to use gzip.)
//
// API:
//
//   ( zlib_compress    ( Vec u ) src )         → ! ( Vec u ) CompressErr
//   ( zlib_compress_at ( Vec u ) src i level ) → ! ( Vec u ) CompressErr
//   ( zlib_decompress  ( Vec u ) src )         → ! ( Vec u ) CompressErr
//
//   ( gzip_compress    ( Vec u ) src )         → ! ( Vec u ) CompressErr
//   ( gzip_compress_at ( Vec u ) src i level ) → ! ( Vec u ) CompressErr
//   ( gzip_decompress  ( Vec u ) src )         → ! ( Vec u ) CompressErr
//
//   …and in pieces, for what is larger than memory: some MB are held, whatever
//   goes through. Each call puts what is ready on the end of `out`.
//   : ~ Gzip z ( gzip_init level )
//   ( gzip_update z data out )                 ( gzip_final z out )
//   : ~ Gunzip z ( gunzip_init max_out )
//   ( gunzip_update z data out ) → !v CompressErr      ( gunzip_final z out ) → !v CompressErr
//
//   ( zstd_compress    ( Vec u ) src )         → ! ( Vec u ) CompressErr
//   ( zstd_compress_at ( Vec u ) src i level ) → ! ( Vec u ) CompressErr
//   ( zstd_decompress  ( Vec u ) src )         → ! ( Vec u ) CompressErr
//
// Memory model:
//
//   * Inputs are BORROWED — the caller still owns the source Vec[u].
//     Outputs are OWNED Vec[u] handles, dropped with their owner.
//   * gzip/zlib encoders frame empty payloads normally; empty compressed
//     input is malformed. gzip decoding accepts complete concatenated members
//     and rejects trailing garbage. zlib decoding requires exactly one stream.
//
// Wire format:
//
//   * `zlib_*` uses the **zlib stream format** (RFC 1950): 2-byte
//     header (CMF + FLG) followed by raw DEFLATE blocks then a 4-byte
//     Adler-32 checksum. Tools like `gzip` / `gunzip` reject this — use
//     `gzip_*` for filesystem / HTTP `Content-Encoding: gzip` interop.
//   * `gzip_*` uses the **gzip file format** (RFC 1952): 10-byte header
//     (`1f 8b` magic, deflate method, mtime, OS), raw DEFLATE body,
//     CRC-32 + ISIZE trailer. Directly interoperable with `gzip` /
//     `gunzip` / `Content-Encoding: gzip`.
//   * `zstd_*` uses Zstandard's frame format (RFC 8878) — directly
//     interoperable with the `zstd` / `unzstd` CLI tools, in both
//     directions, which `tools/zstd_gate.sh` checks against those very
//     tools.
//
// Compression levels:
//   * zlib, gzip: 0 (no compression) … 9 (smallest). Default 6. 1 and 2
//     take the last match there is, 3 and up plan the cheapest way. See
//     `std/deflate_encode.nu`.
//   * zstd: 1 … 19. Default 3. Levels up to 12 are greedy with lazy
//     matching; 13 and up run the optimal parser. See `std/zstd.nu`.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/deflate.nu`  // pure-NURL DEFLATE/inflate + crc32/adler32
$ `stdlib/std/zstd.nu`  // pure-NURL Zstandard (RFC 8878)

: | CompressErr {
    CompressBufTooSmall  // decoded output would exceed the caller cap
    CompressData  // malformed framing, stream or checksum
    CompressMemory  // libz Z_MEM_ERROR / zstd out-of-memory
    CompressOther
}

@ compress_err_name CompressErr e → s {
    ^ ?? e {
        CompressBufTooSmall → `CompressBufTooSmall`
        CompressData → `CompressData`
        CompressMemory → `CompressMemory`
        CompressOther → `CompressOther`
    }
}

// ── DEFLATE framing helpers (over stdlib/std/deflate.nu) ────────────

@ __df_to_compress_err DeflateErr e → CompressErr {
    ^ ?? e {
        DeflateBadBlock → # CompressErr CompressData
        DeflateBadCode → # CompressErr CompressData
        DeflateBadLength → # CompressErr CompressData
        DeflateBadDist → # CompressErr CompressData
        DeflateTruncated → # CompressErr CompressData
        DeflateOther → # CompressErr CompressOther
        DeflateLimit → # CompressErr CompressBufTooSmall
    }
}

@ __df_be32 ( Vec u ) v i x → v {
    ( vec_push [u] v # u & >> x 24 255 )
    ( vec_push [u] v # u & >> x 16 255 )
    ( vec_push [u] v # u & >> x 8 255 )
    ( vec_push [u] v # u & x 255 )
}

@ __df_le32 ( Vec u ) v i x → v {
    ( vec_push [u] v # u & x 255 )
    ( vec_push [u] v # u & >> x 8 255 )
    ( vec_push [u] v # u & >> x 16 255 )
    ( vec_push [u] v # u & >> x 24 255 )
}

// ── zlib public API ───────────────────────────────────────────────

@ zlib_compress ( Vec u ) src → !( Vec u ) CompressErr {
    ^ ( zlib_compress_at src 6 )
}

// zlib stream (RFC 1950): 2-byte header (0x78 and one that tells the level's
// class) + raw DEFLATE + 4-byte big-endian Adler-32.
@ zlib_compress_at ( Vec u ) src i level → !( Vec u ) CompressErr {
    : ( Vec u ) body ( deflate_at src level )
    : ( Vec u ) out ( vec_with_cap [u] + ( vec_len [u] body ) 6 )
    ( vec_push [u] out # u 120 )  // CMF 0x78
    // FLG: FLEVEL 0 to 3, and what makes the two bytes a multiple of 31
    ( vec_push [u] out # u ? < level 2 1 ? < level 6 94 ? == level 6 156 218 )
    ( vec_extend [u] out body )
    ( __df_be32 out ( adler32 src ) )
    ^ @ !( Vec u ) CompressErr { T out }
}

@ zlib_decompress ( Vec u ) src → !( Vec u ) CompressErr {
    ^ ( zlib_decompress_max src 0 )
}

// zlib_decompress with an output cap (0 = unlimited): the decoder stops
// with CompressBufTooSmall the moment the output would pass `max_out` —
// the decompression-bomb guard an HTTP client needs before it trusts a
// Content-Encoding: deflate body.
@ __df_read_be32 * u data i pos → i {
    ^ | | << # i . data pos 24 << # i . data + pos 1 16
    | << # i . data + pos 2 8 # i . data + pos 3
}

@ __df_read_le32 * u data i pos → i {
    ^ | | # i . data pos << # i . data + pos 1 8
    | << # i . data + pos 2 16 << # i . data + pos 3 24
}

@ zlib_decompress_max ( Vec u ) src i max_out → !( Vec u ) CompressErr {
    : i n ( vec_len [u] src )
    ? < n 8 { ^ @ !( Vec u ) CompressErr { F CompressData } } {}
    : *u data ( vec_data [u] src )
    : i cmf # i . data 0
    : i flg # i . data 1
    // RFC 1950: DEFLATE, at most 32 KiB, FCHECK divisible by 31.
    // This API has no preset dictionary argument, so FDICT is unsupported.
    ? | != & cmf 15 8 | > >> cmf 4 7
    | != % + << cmf 8 flg 31 0 != & flg 32 0 {
        ^ @ !( Vec u ) CompressErr { F CompressData }
    } {}
    : i window << 1 + >> cmf 4 8
    ?? ( _inflate_prefix_window src 2 ? > max_out 0 max_out -1 window ) {
        F error → ^ @ !( Vec u ) CompressErr { F ( __df_to_compress_err error ) }
        T decoded → {
            : i trailer + 2 . decoded consumed
            : b valid & == trailer - n 4
            == ( adler32 . decoded bytes ) ( __df_read_be32 data - n 4 )
            ? ! valid {
                ^ @ !( Vec u ) CompressErr { F CompressData }
            } {}
            ^ @ !( Vec u ) CompressErr { T . decoded bytes }
        }
    }
}

// ── gzip public API ───────────────────────────────────────────────

@ gzip_compress ( Vec u ) src → !( Vec u ) CompressErr {
    ^ ( gzip_compress_at src 6 )
}

// gzip stream (RFC 1952): 10-byte header + raw DEFLATE + CRC-32 (LE) +
// ISIZE (LE, length mod 2^32).
@ gzip_compress_at ( Vec u ) src i level → !( Vec u ) CompressErr {
    : i n ( vec_len [u] src )
    : ( Vec u ) body ( deflate_at src level )
    : ( Vec u ) out ( vec_with_cap [u] + ( vec_len [u] body ) 18 )
    ( __gzip_head out level )
    ( vec_extend [u] out body )
    ( __df_le32 out ( crc32 src ) )
    ( __df_le32 out & n 4294967295 )
    ^ @ !( Vec u ) CompressErr { T out }
}

@ __gzip_head ( Vec u ) out i level → v {
    ( vec_push [u] out # u 31 )  // ID1 0x1f
    ( vec_push [u] out # u 139 )  // ID2 0x8b
    ( vec_push [u] out # u 8 )  // CM = deflate
    ( vec_push [u] out # u 0 )  // FLG
    ( vec_push [u] out # u 0 ) ( vec_push [u] out # u 0 )
    ( vec_push [u] out # u 0 ) ( vec_push [u] out # u 0 )  // MTIME = 0
    ( vec_push [u] out # u ? >= level 9 2 ? == level 1 4 0 )  // XFL
    ( vec_push [u] out # u 255 )  // OS = unknown
}

// A gzip stream being written.
: Gzip {
    Deflater body
    i level
    i crc
    i n  // how long the input is so far
    b begun
}

@ gzip_init i level → Gzip { ^ @ Gzip { ( deflate_init level ) level 0 0 F } }

// The input goes on with `data`; what is ready of the stream goes on the end
// of `out`.
@ gzip_update inout Gzip z ( Vec u ) data ( Vec u ) out → v {
    ? ! . z begun { ( __gzip_head out . z level ) = . z begun T } {}
    = . z crc ( crc32_update . z crc data )
    = . z n + . z n ( vec_len [u] data )
    ( deflate_update . z body data out )
}

// The input has ended: the rest of the stream. `z` is spent.
@ gzip_final inout Gzip z ( Vec u ) out → v {
    ? ! . z begun { ( __gzip_head out . z level ) = . z begun T } {}
    ( deflate_final . z body out )
    ( __df_le32 out . z crc )
    ( __df_le32 out & . z n 4294967295 )
}

@ gzip_decompress ( Vec u ) src → !( Vec u ) CompressErr {
    ^ ( gzip_decompress_max src 0 )
}

// Parse one RFC 1952 member header and return its DEFLATE offset.
@ __gzip_header ( Vec u ) src i start → !i CompressErr {
    : i n ( vec_len [u] src )
    ? < - n start 10 { ^ @ !i CompressErr { F CompressData } } {}
    : *u data ( vec_data [u] src )
    : i flags # i . data + start 3
    ? | != # i . data start 31 | != # i . data + start 1 139
    | != # i . data + start 2 8 != & flags 224 0 {
        ^ @ !i CompressErr { F CompressData }
    } {}
    : ~ i pos + start 10
    ? != & flags 4 0 {
        ? < - n pos 2 { ^ @ !i CompressErr { F CompressData } } {}
        : i extra | # i . data pos << # i . data + pos 1 8
        = pos + pos 2
        ? > extra - n pos { ^ @ !i CompressErr { F CompressData } } {}
        = pos + pos extra
    } {}
    // Optional strings include their terminating NUL.
    : ~ i flag 8
    ~ <= flag 16 {
        ? != & flags flag 0 {
            ~ & < pos n != # i . data pos 0 { = pos + pos 1 }
            ? >= pos n { ^ @ !i CompressErr { F CompressData } } {}
            = pos + pos 1
        } {}
        = flag * flag 2
    }
    ? != & flags 2 0 {
        ? < - n pos 2 { ^ @ !i CompressErr { F CompressData } } {}
        : ( Vec u ) header ( vec_new [u] )
        ( bytes_extend_raw header # s + # i data start - pos start )
        : i actual & ( crc32 header ) 65535
        : i expected | # i . data pos << # i . data + pos 1 8
        ? != actual expected { ^ @ !i CompressErr { F CompressData } } {}
        = pos + pos 2
    } {}
    ^ @ !i CompressErr { T pos }
}

: GzipMember { ( Vec u ) bytes i next }

// `limit` is exact: zero permits only an empty member; -1 is unlimited.
@ __gzip_member ( Vec u ) src i start i limit → !GzipMember CompressErr {
    : i body ?? ( __gzip_header src start ) {
        T offset → offset
        F error → { ^ @ !GzipMember CompressErr { F error } }
    }
    : !Inflated DeflateErr result ( _inflate_prefix_window src body limit 32768 )
    ?? result {
        F error → ^ @ !GzipMember CompressErr { F ( __df_to_compress_err error ) }
        T decoded → {
            : i trailer + body . decoded consumed
            : *u data ( vec_data [u] src )
            : ~ b valid >= - ( vec_len [u] src ) trailer 8
            ? valid {
                = valid & == ( crc32 . decoded bytes ) ( __df_read_le32 data trailer )
                == & ( vec_len [u] . decoded bytes ) 4294967295 ( __df_read_le32 data + trailer 4 )
            } {}
            ? ! valid {
                ^ @ !GzipMember CompressErr { F CompressData }
            } {}
            ^ @ !GzipMember CompressErr { T @ GzipMember { . decoded bytes + trailer 8 } }
        }
    }
}

// Strict gzip with an output cap across ALL members (0 = unlimited).
// Each member has independent DEFLATE history, CRC-32 and ISIZE. No zlib
// autodetection and no ignored suffix; framing decides which codec to call.
@ gzip_decompress_max ( Vec u ) src i max_out → !( Vec u ) CompressErr {
    ? == ( vec_len [u] src ) 0 { ^ @ !( Vec u ) CompressErr { F CompressData } } {}
    : ( Vec u ) out ( vec_new [u] )
    : ~ i pos 0
    ~ < pos ( vec_len [u] src ) {
        : i remaining ? > max_out 0 - max_out ( vec_len [u] out ) -1
        ?? ( __gzip_member src pos remaining ) {
            F error → {
                ^ @ !( Vec u ) CompressErr { F error }
            }
            T member → {
                ( vec_extend [u] out . member bytes )
                = pos . member next
            }
        }
    }
    ^ @ !( Vec u ) CompressErr { T out }
}

// A gzip stream being read: a member after the other, each a header, what
// DEFLATE made of its bytes, and their checksum and number.
: Gunzip {
    Inflater body
    b inside  // a member's header is read, its trailer is not
    ( Vec u ) held  // …else the input that waits: a header or a trailer to be
    i window  // how much of the input the part at hand gets next
    b trailer  // which of the two
    i crc
    i n
    i max_out
    i made  // bytes produced, all members together
    b any  // a member is whole
}

// `max_out` bytes at the most are produced (0: any number).
@ gunzip_init i max_out → Gunzip { ^ @ Gunzip { ( inflate_init max_out ) F ( vec_new [u] ) GZIP_WINDOW F 0 0 max_out 0 F } }

// The stream goes on with `data`; what is ready of the bytes it stands for goes
// on the end of `out`. An error is found as soon as the input shows it: what is
// in `out` by then is the bytes before it, not yet checked against a sum.
@ gunzip_update inout Gunzip z ( Vec u ) data ( Vec u ) out → !v CompressErr { ^ ( __gunzip_run z data F out ) }

// The input has ended: the rest of the bytes, or CompressData where it has not
// ended with a whole member.
@ gunzip_final inout Gunzip z ( Vec u ) out → !v CompressErr {
    \ ( __gunzip_run z ( vec_new [u] ) T out )
    ? | | . z inside . z trailer | ! . z any > ( vec_len [u] . z held ) 0 { ^ @ !v CompressErr { F CompressData } } {}
    ^ @ !v CompressErr { T 0 }
}

: i GZIP_WINDOW 1024

// (A header names no more than 64 KB of extra bytes, a file and a comment.)
: i GZIP_HEAD_MOST 1048576

// `data` goes to the parts of a member a window at a time, each twice as long as the
// one before it: one piece may hold thousands of small members, and whatever a part
// was handed beyond its end is copied for nothing.
@ __gunzip_run inout Gunzip z ( Vec u ) data b final ( Vec u ) out → !v CompressErr {
    : i n ( vec_len [u] data )
    : ~ i at 0  // what is behind it is not taken yet
    ~ T {
        : i left - n at
        : i take ? < left . z window left . z window
        ? . z inside {
            : i from ( vec_len [u] out )
            : ~ ! v DeflateErr r ( _inflate_more . z body ( slice_window [u] ( slice_from_vec [u] data ) at take ) out )
            ? & final == take left { ?? r { T _ → { ? ! ( inflate_ended . z body ) { = r ( inflate_final . z body out ) } {} } F _ → {} } } {}
            : i made - ( vec_len [u] out ) from
            = . z crc ( crc32_update_slice . z crc ( slice_window [u] ( slice_from_vec [u] out ) from made ) )
            = . z n + . z n made
            = . z made + . z made made
            ?? r { T _ → {} F e → { ^ @ !v CompressErr { F ( __df_to_compress_err e ) } } }
            = at + at take
            ? ! ( inflate_ended . z body ) {
                ? == at n { ^ @ !v CompressErr { T 0 } } {}
                = . z window * . z window 2
                continue
            } {}
            // (The stream's end is known with its last byte: what is left over is of
            // this window.)
            = at - at ( _inflate_rest_len . z body )
            = . z inside F
            = . z trailer T
            continue
        } {}
        : i had ( vec_len [u] . z held )
        ? . z trailer {
            : i want ? < left - 8 had left - 8 had
            ( bytes_extend_slice . z held ( slice_window [u] ( slice_from_vec [u] data ) at want ) )
            = at + at want
            ? < + had want 8 { ^ @ !v CompressErr { T 0 } } {}
            : *u p ( vec_data [u] . z held )
            ? | != . z crc ( __df_read_le32 p 0 ) != & . z n 4294967295 ( __df_read_le32 p 4 ) { ^ @ !v CompressErr { F CompressData } } {}
            ( vec_clear [u] . z held )
            = . z trailer F
            = . z any T
            = . z window GZIP_WINDOW
            continue
        } {}
        ? & == had 0 == left 0 { ^ @ !v CompressErr { T 0 } } {}
        // (Zeros behind a whole member are none of it: they fill a block of a tape, or
        // a file up to its size.)
        ? && . z any && == had 0 == # i ( vec_at [u] data at ) 0 {
            ~ && < at n == # i ( vec_at [u] data at ) 0 { = at + at 1 }
            continue
        } {}
        ( bytes_extend_slice . z held ( slice_window [u] ( slice_from_vec [u] data ) at take ) )
        = at + at take
        : i have + had take
        ?? ( __gzip_header . z held 0 ) {
            T body → {
                // (…of this window, too: a header that was whole before it would have
                // been read then.)
                = at - at - have body
                ( _inflate_restart . z body ? > . z max_out 0 - . z max_out . z made -1 )
                ( vec_clear [u] . z held )
                = . z window GZIP_WINDOW
                = . z inside T
                = . z crc 0
                = . z n 0
            }
            F e → {
                // Is there more of it to come?
                : b may && && < have GZIP_HEAD_MOST | ! final < at n || < have 3 ( __gzip_magic . z held )
                ? ! may { ^ @ !v CompressErr { F e } } {}
                ? == at n { ^ @ !v CompressErr { T 0 } } {}
                = . z window * . z window 2
            }
        }
    }
    ^ @ !v CompressErr { T 0 }
}

@ __gzip_magic ( Vec u ) v → b { ^ & & == 31 # i ( vec_at [u] v 0 ) == 139 # i ( vec_at [u] v 1 ) == 8 # i ( vec_at [u] v 2 ) }

// ── zstd public API ───────────────────────────────────────────────
//
// Zstandard is `std/zstd.nu` — pure NURL, no library underneath. These
// wrappers exist so a caller that already speaks `CompressErr` does not
// have to learn a second error type.

@ __zstd_to_compress_err ZstdErr e → CompressErr {
    ^ ?? e {
        ZstdTooLarge → # CompressErr CompressMemory
        _ → # CompressErr CompressData
    }
}

@ zstd_compress ( Vec u ) src → !( Vec u ) CompressErr {
    ^ ( zstd_compress_at src 3 )
}

@ zstd_compress_at ( Vec u ) src i level → !( Vec u ) CompressErr {
    : i n ( vec_len [u] src )
    ? <= n 0 {
        ^ @ !( Vec u ) CompressErr { T ( vec_new [u] ) }
    } {}
    ^ @ !( Vec u ) CompressErr { T ( zstd_encode_at src level ) }
}

@ zstd_decompress ( Vec u ) src → !( Vec u ) CompressErr {
    : i n ( vec_len [u] src )
    ? <= n 0 {
        ^ @ !( Vec u ) CompressErr { T ( vec_new [u] ) }
    } {}
    ?? ( zstd_decode src ) {
        T out → { ^ @ !( Vec u ) CompressErr { T out } }
        F e → { ^ @ !( Vec u ) CompressErr { F ( __zstd_to_compress_err e ) } }
    }
}

// ── Raw-DEFLATE streaming codec (RFC 1951, no zlib/gzip wrapper) ────
//
// The `zlib_*` / `gzip_*` helpers above are one-shot streams. RFC 7692
// WebSocket permessage-deflate instead needs a PERSISTENT stream that
// survives across many messages so the LZ77 sliding window carries over
// ("context takeover"), and each message is flushed with Z_SYNC_FLUSH
// rather than ended with a final block. This section exposes that as
// a reusable raw-DEFLATE codec — raw because permessage-deflate frames
// carry bare DEFLATE blocks with no zlib header or Adler-32 trailer.
//
//   ( raw_deflate_new   i window_bits i level ) → ! ZDeflate CompressErr
//   ( raw_deflate_block ZDeflate d ( Vec u ) in ) → ! ( Vec u ) CompressErr
//   ( raw_deflate_reset ZDeflate d )               → v   // drop the window
//   ( raw_deflate_free  ZDeflate d )               → v   early release (optional)
//   ( raw_inflate_new   i window_bits )            → ! ZInflate CompressErr
//   ( raw_inflate_block ZInflate d ( Vec u ) in i max_out )
//                                                  → ! ( Vec u ) CompressErr
//   ( raw_inflate_reset ZInflate d )               → v
//   ( raw_inflate_free  ZInflate d )               → v   early release (optional)
//
// `window_bits` is clamped to [9, 15]. libz changes a raw-deflate
// windowBits of 8 to 9 internally (and 8 is unusable for raw inflate),
// so 8 is treated as 9; callers needing a true 256-byte window are out
// of scope. A deflater and the matching inflater MUST agree the encoder
// never exceeds the inflater's window — inflating at 15 (the max) is
// always safe regardless of the encoder's choice.
//
// Memory: ZDeflate / ZInflate own their history vectors and are dropped
// with them by their owner; `*_free` releases one early.

// A persistent raw-DEFLATE compressor. `history` is the uncompressed
// window carried across messages so emitted matches can back-reference
// prior messages (context takeover). raw_deflate_reset drops it.
: ZDeflate { ( Vec u ) history }

// A persistent raw-INFLATE decompressor. `history` is the LZ77 window
// carried across messages so context-takeover streams (a peer that
// back-references prior messages) decode correctly.
: ZInflate { ( Vec u ) history }

@ raw_deflate_new i window_bits i level → !ZDeflate CompressErr {
    ^ @ !ZDeflate CompressErr { T @ ZDeflate { ( vec_new [u] ) } }
}

// Compress one message into a non-final fixed block + sync-flush; the
// output ends with the 00 00 FF FF marker (RFC 7692 §7.2.1 strips it
// before framing). The sliding window is RETAINED across calls (context
// takeover) unless raw_deflate_reset is invoked.
@ raw_deflate_block ZDeflate d ( Vec u ) input → !( Vec u ) CompressErr {
    : ( Vec u ) out ( deflate_block_dict . d history input )
    // Extend the window with this message, trimmed to the last 32 KiB.
    ( bytes_extend_bytes . d history input )
    : i hl ( vec_len [u] . d history )
    ? > hl 32768 {
        : *u hp ( vec_data [u] . d history )
        ( nurl_memmove hp # *u + # i hp - hl 32768 32768 )
        : b _t ( vec_set_len [u] . d history 32768 )
    } {}
    ^ @ !( Vec u ) CompressErr { T out }
}

@ raw_deflate_reset ZDeflate d → v {
    : b _r ( vec_set_len [u] . d history 0 )
}

@ raw_deflate_free sink ZDeflate d → v {}

@ raw_inflate_new i window_bits → !ZInflate CompressErr {
    ^ @ !ZInflate CompressErr { T @ ZInflate { ( vec_new [u] ) } }
}

// Decompress one message. The caller appends the 4-byte 00 00 FF FF tail
// (RFC 7692 §7.2.2) before calling. The sliding window is RETAINED across
// calls unless raw_inflate_reset is invoked. `max_out` (>0) caps the
// per-message output as a decompression-bomb guard.
@ raw_inflate_block ZInflate d ( Vec u ) input i max_out → !( Vec u ) CompressErr {
    : i n ( vec_len [u] input )
    ? <= n 0 { ^ @ !( Vec u ) CompressErr { T ( vec_new [u] ) } } {}
    : !( Vec u ) DeflateErr r ( inflate_stream . d history input max_out )
    ?? r {
        F e → {
            : CompressErr ce ( __df_to_compress_err e )
            ^ @ !( Vec u ) CompressErr { F ce }
        }
        T out → ^ @ !( Vec u ) CompressErr { T out }
    }
}

@ raw_inflate_reset ZInflate d → v {
    : b _r ( vec_set_len [u] . d history 0 )
}

@ raw_inflate_free sink ZInflate d → v {}
