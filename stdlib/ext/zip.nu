// stdlib/ext/zip.nu — ZIP archive read/write (store + deflate).
//
// THE interchange container (xlsx / docx / epub / jar are all zip).
// In-memory archives over ( Vec u ) — pair with read_file_bytes /
// write_file_bytes for files. Compression uses the pure-NURL DEFLATE
// codec (stdlib/std/deflate.nu via ext/compress.nu) — zip stores bare
// raw deflate streams, so `deflate`/`inflate` are used directly.
//
// Writer (builder):
//   ( zip_new )                            → Zip
//   ( zip_add Zip s name ( Vec u ) data )  → ! v ZipErr   deflate, or store
//                                            when deflate isn't smaller
//   ( zip_add_stored Zip s name ( Vec u ) data ) → ! v ZipErr   force store
//   ( zip_finish Zip )                     → ( Vec u )    archive bytes;
//                                            the builder is spent
// Reader:
//   ( zip_open ( Vec u ) bytes )           → ! ZipArchive ZipErr
//       over a copy of `bytes` the archive keeps
//   ( zip_open_owned ( Vec u ) bytes )     → ! ZipArchive ZipErr
//       takes `bytes` over instead of copying them
//   ( zip_open_mapped MappedFile m )       → ! ZipArchive ZipErr
//       over a file mapping (stdlib/std/mmap.nu) it shares — read an
//       archive far larger than RAM without copying it in
//   ( zip_source ZipArchive )              → MappedFile   what it reads
//   ( zip_count ZipArchive )               → i
//   ( zip_name_at ZipArchive i )           → ? String     owned copy
//   ( zip_size_at ZipArchive i )           → ? i          uncompressed size
//   ( zip_csize_at ZipArchive i )          → ? i          compressed size
//   ( zip_method_at ZipArchive i )         → ? i          0 store, 8 deflate
//   ( zip_data_off ZipArchive i )          → i            absolute offset of
//       the entry's data within the source, -1 when the local header is
//       unreadable. With method 0 this addresses the bytes in place —
//       the zero-copy path for mmap-backed archives.
//   ( zip_extract ZipArchive i )           → ! ( Vec u ) ZipErr   crc-checked
//   ( zip_extract_name ZipArchive s name ) → ! ( Vec u ) ZipErr
//   ( zip_find ZipArchive s name )         → i            index, -1 absent
//   ( zip_close ZipArchive )               → v            early release
//                                            (optional)
//
// Zip and ZipArchive are handles: every copy is the same builder /
// archive, and the last owner releases it (an archive, the source it
// reads with it).
//
// Determinism: entries carry a fixed DOS timestamp (1980-01-01), so
// identical inputs produce byte-identical archives.
//
// ZIP64 is read-only: archives past 4 GiB or 65535 entries open and
// extract, but the writer still refuses to emit them (ZipTooLarge).
//
// Out of scope: encryption, and data descriptors (bit 3) on WRITE; on
// READ, descriptor-flagged entries work because the central directory
// carries the real sizes/crc.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/ext/compress.nu`  // pure deflate/inflate + crc32 (via std/deflate.nu)
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/mmap.nu`

: | ZipErr {
    ZipBadArchive  // no/garbled end-of-central-directory or headers
    ZipUnsupported  // zip64 / encrypted / unknown compression method
    ZipCrc  // extracted bytes fail the stored CRC-32
    ZipInflate  // deflate stream is corrupt
    ZipDeflate  // compression failed
    ZipNotFound  // zip_extract_name: no such entry
    ZipTooLarge  // would need zip64
}

@ zip_err_name ZipErr e → s {
    ^ ?? e {
        ZipBadArchive → `bad-archive`
        ZipUnsupported → `unsupported`
        ZipCrc → `crc-mismatch`
        ZipInflate → `inflate-error`
        ZipDeflate → `deflate-error`
        ZipNotFound → `not-found`
        ZipTooLarge → `too-large`
    }
}

// ── little-endian byte helpers ──────────────────────────────────────

@ __zip_push_u16 ( Vec u ) out i v → v {
    ( vec_push [u] out # u & v 255 )
    ( vec_push [u] out # u & / v 256 255 )
}

@ __zip_push_u32 ( Vec u ) out i v → v {
    ( vec_push [u] out # u & v 255 )
    ( vec_push [u] out # u & / v 256 255 )
    ( vec_push [u] out # u & / v 65536 255 )
    ( vec_push [u] out # u & / v 16777216 255 )
}

@ __zip_rd_u16 ( Slice u ) p i off → i { ^ ( slice_u16_le p off ) }

@ __zip_rd_u32 ( Slice u ) p i off → i { ^ ( slice_u32_le p off ) }

// 64-bit LE. ZIP64 sizes and offsets are u64 on the wire; NURL's `i` is
// signed, so a value with bit 63 set comes back negative — callers treat
// that as "impossible for a real file" and reject it, same as any other
// out-of-range extent.
@ __zip_rd_u64 ( Slice u ) p i off → i { ^ ( slice_u64_le p off ) }

// ── raw deflate / inflate (windowBits −15) ──────────────────────────

// Compress src → fresh Vec of raw DEFLATE. None when it produced no gain
// (caller stores instead).
@ __zip_deflate ( Vec u ) src → ?( Vec u ) {
    : i srclen ( vec_len [u] src )
    ? <= srclen 0 { ^ @ ?( Vec u ) { F } } {}
    : ( Vec u ) out ( deflate src )
    ? >= ( vec_len [u] out ) srclen { ^ @ ?( Vec u ) { F } } {}  // no gain → store
    ^ @ ?( Vec u ) { T out }
}

// Inflate exactly `usize` bytes out of src[off .. off+csize).
@ __zip_inflate ( Slice u ) src i off i csize i usize → ?( Vec u ) {
    : ( Vec u ) raw ( slice_to_vec [u] ( slice_window [u] src off csize ) )
    : !( Vec u ) DeflateErr r ( inflate raw )
    ?? r {
        F _ → ^ @ ?( Vec u ) { F }
        T out → {
            ? != ( vec_len [u] out ) usize { ^ @ ?( Vec u ) { F } } {}
            ^ @ ?( Vec u ) { T out }
        }
    }
}

// ── writer ──────────────────────────────────────────────────────────
//
// Zip builder: `body` accumulates local headers + file data as they
// are added; `central` accumulates the matching central-directory
// records; `count` entries so far. Offsets are byte positions in body.

: ZipImpl { i count ( Vec u ) body ( Vec u ) central }

: Zip { ( Shared ZipImpl ) ctl }

@ Zip_share Zip h → Zip { ^ @ Zip { ( shared_clone [ZipImpl] . h ctl ) } }

@ Zip_drop sink Zip h → v {}

@ __Zip_ptr Zip h → *ZipImpl { ^ ( shared_ptr [ZipImpl] . h ctl ) }

: i ZIP_DOSDATE 33  // 1980-01-01 → (0<<9)|(1<<5)|1

@ zip_new → Zip {
    ^ @ Zip { ( shared_new [ZipImpl] @ ZipImpl { 0 ( vec_new [u] ) ( vec_new [u] ) } ) }
}

// Shared add: method 8 with `comp` bytes, or method 0 when comp is None.
@ __zip_add_entry Zip z__h s name ( Vec u ) data ? ( Vec u ) comp → !v ZipErr {
    : *ZipImpl z ( __Zip_ptr z__h )
    : i namelen ( nurl_str_len name )
    : i usize ( vec_len [u] data )
    ? | > usize 4294967295 > namelen 65535 { ^ @ !v ZipErr { F ZipTooLarge } } {}
    : i crc ( crc32 data )
    : i offset ( vec_len [u] . z body )
    ? > offset 4294967295 { ^ @ !v ZipErr { F ZipTooLarge } } {}
    : ~ i method 0
    : ~ i csize usize
    ?? comp { T c → { = method 8 = csize ( vec_len [u] c ) } F → {} }
    // ── local file header ──
    : ( Vec u ) b . z body
    ( __zip_push_u32 b 0x04034b50 )
    ( __zip_push_u16 b 20 )  // version needed
    ( __zip_push_u16 b 0 )  // flags
    ( __zip_push_u16 b method )
    ( __zip_push_u16 b 0 )  // dos time
    ( __zip_push_u16 b ZIP_DOSDATE )
    ( __zip_push_u32 b crc )
    ( __zip_push_u32 b csize )
    ( __zip_push_u32 b usize )
    ( __zip_push_u16 b namelen )
    ( __zip_push_u16 b 0 )  // extra len
    ( bytes_extend_str b name )
    ?? comp {
        T c → {
            : i cn ( vec_len [u] c )
            : *u cp ( vec_data [u] c )
            : ~ i k 0
            ~ < k cn { ( vec_push [u] b . cp k ) = k + k 1 }
        }
        F → {
            : *u dp ( vec_data [u] data )
            : ~ i k 0
            ~ < k usize { ( vec_push [u] b . dp k ) = k + k 1 }
        }
    }
    // ── central directory record ──
    : ( Vec u ) cd . z central
    ( __zip_push_u32 cd 0x02014b50 )
    ( __zip_push_u16 cd 20 )  // version made by
    ( __zip_push_u16 cd 20 )  // version needed
    ( __zip_push_u16 cd 0 )  // flags
    ( __zip_push_u16 cd method )
    ( __zip_push_u16 cd 0 )  // dos time
    ( __zip_push_u16 cd ZIP_DOSDATE )
    ( __zip_push_u32 cd crc )
    ( __zip_push_u32 cd csize )
    ( __zip_push_u32 cd usize )
    ( __zip_push_u16 cd namelen )
    ( __zip_push_u16 cd 0 )  // extra
    ( __zip_push_u16 cd 0 )  // comment
    ( __zip_push_u16 cd 0 )  // disk start
    ( __zip_push_u16 cd 0 )  // internal attrs
    ( __zip_push_u32 cd 0 )  // external attrs
    ( __zip_push_u32 cd offset )
    ( bytes_extend_str cd name )
    = . z count + . z count 1
    ^ @ !v ZipErr { T 0 }
}

@ zip_add Zip z s name ( Vec u ) data → !v ZipErr {
    : ?( Vec u ) comp ( __zip_deflate data )
    ^ ( __zip_add_entry z name data comp )
}

@ zip_add_stored Zip z s name ( Vec u ) data → !v ZipErr {
    ^ ( __zip_add_entry z name data @ ?( Vec u ) { F } )
}

// Append the central directory + end record; returns the archive. The
// body leaves the builder (moved, not copied); the builder is spent.
@ zip_finish Zip z__h → ( Vec u ) {
    : *ZipImpl z ( __Zip_ptr z__h )
    : ( Vec u ) out ( mem_replace [( Vec u )] . z body ( vec_new [u] ) )  // the archive leaves the builder
    : i cd_off ( vec_len [u] out )
    : i cd_len ( vec_len [u] . z central )
    : i count . z count
    : *u cp ( vec_data [u] . z central )
    : ~ i k 0
    ~ < k cd_len { ( vec_push [u] out . cp k ) = k + k 1 }
    ( __zip_push_u32 out 0x06054b50 )  // EOCD
    ( __zip_push_u16 out 0 )  // disk
    ( __zip_push_u16 out 0 )  // cd disk
    ( __zip_push_u16 out count )
    ( __zip_push_u16 out count )
    ( __zip_push_u32 out cd_len )
    ( __zip_push_u32 out cd_off )
    ( __zip_push_u16 out 0 )  // comment len
    ^ out
}

// ── reader ──────────────────────────────────────────────────────────
//
// ZipArchive: the entry count, the entries, and the source it reads — a
// MappedFile it owns or shares, read through checked views, so no entry,
// however the file lies about it, reads outside the source, and the
// source lives as long as the archive does.
// Entries are a flat i64 array, 8 slots each:
//   0 name_off (into source)  1 name_len  2 method  3 csize
//   4 usize    5 local_hdr_off            6 crc     7 link
// `link`: from _ZIP_SCAN entries on, zip_find goes by hash chains (__zip_link).
// Entry k stands in for bucket k: the low half of its link is the first entry
// of that bucket, the high half the next one of the chain entry k is on (both
// as number + 1, 0 for none). In a process that gets no randomness for its
// hash key an archive is opened without chains, and `linked` says so.

// From this many entries on a name is looked for by its hash.
: i _ZIP_SCAN 32

: ZipArchiveImpl {
    i count
    ( Vec i ) entries
    b linked
    MappedFile src
}

: ZipArchive { ( Arc ZipArchiveImpl ) a }

@ ZipArchive_share ZipArchive h → ZipArchive { ^ @ ZipArchive { ( arc_clone [ZipArchiveImpl] . h a ) } }

@ ZipArchive_drop sink ZipArchive h → v {}

// SAFETY: the directory is complete before the handle exists and stays as made,
// and the bytes are a MappedFile's, itself Sync. Not derived: a library handle
// has to say so (stdlib/core/marker.nu).
% Sync ZipArchive {}

@ zip_count ZipArchive h → i { ^ . ( arc_get [ZipArchiveImpl] . h a ) count }

@ __zip_entry ZipArchive h i idx i field → i {
    ^ ( vec_at [i] . ( arc_get [ZipArchiveImpl] . h a ) entries + * idx 8 field )
}

// The source the archive reads: a copy of the same mapping.
@ zip_source ZipArchive h → MappedFile { ^ ( MappedFile_share . ( arc_get [ZipArchiveImpl] . h a ) src ) }

// Pull the ZIP64 overrides for one central-directory record out of its
// extra-field block. The 0x0001 extra carries only the members whose
// 32-bit slot was saturated, in a fixed order, so which ones are present
// is decided by the 32-bit values — not by the extra's length.
// Writes the resolved triple into out[0..2]; returns F on a malformed
// extra block.
@ __zip_zip64_extra ( Slice u ) p i xoff i xlen i csize32 i usize32 i lho32 ( Vec i ) out → b {
    ( vec_put [i] out 0 csize32 )
    ( vec_put [i] out 1 usize32 )
    ( vec_put [i] out 2 lho32 )
    : ~ i q xoff
    : i xend + xoff xlen
    ~ <= + q 4 xend {
        : i id ( __zip_rd_u16 p q )
        : i sz ( __zip_rd_u16 p + q 2 )
        ? > + + q 4 sz xend { ^ F } {}
        ? == id 1 {
            : ~ i r + q 4
            ? == usize32 4294967295 {
                ? > + r 8 + + q 4 sz { ^ F } {}
                ( vec_put [i] out 1 ( __zip_rd_u64 p r ) )
                = r + r 8
            } {}
            ? == csize32 4294967295 {
                ? > + r 8 + + q 4 sz { ^ F } {}
                ( vec_put [i] out 0 ( __zip_rd_u64 p r ) )
                = r + r 8
            } {}
            ? == lho32 4294967295 {
                ? > + r 8 + + q 4 sz { ^ F } {}
                ( vec_put [i] out 2 ( __zip_rd_u64 p r ) )
                = r + r 8
            } {}
            ^ T
        } {}
        = q + + q 4 sz
    }
    // No 0x0001 extra: only well-formed if nothing was saturated.
    ^ & & != csize32 4294967295 != usize32 4294967295 != lho32 4294967295
}

// An archive over a copy of `bytes` (the caller keeps its own).
@ zip_open ( Vec u ) bytes → !ZipArchive ZipErr {
    ^ ( zip_open_mapped ( mapped_of_bytes ( slice_to_vec [u] ( slice_from_vec [u] bytes ) ) ) )
}

// An archive over `bytes` themselves: it takes them over.
@ zip_open_owned sink ( Vec u ) bytes → !ZipArchive ZipErr {
    ^ ( zip_open_mapped ( mapped_of_bytes bytes ) )
}

// An archive over a file mapping it shares (stdlib/std/mmap.nu). Nothing
// is copied: the entry table holds offsets into the mapping, so a
// multi-GB archive costs no RAM.
@ zip_open_mapped MappedFile m → !ZipArchive ZipErr {
    : ( Slice u ) p ( mapped_bytes m )
    : i n ( slice_len [u] p )
    ? < n 22 { ^ @ !ZipArchive ZipErr { F ZipBadArchive } } {}
    // find EOCD: scan back from n-22 over the ≤64K comment window
    : ~ i eocd -1
    : ~ i scan - n 22
    : i lo ? > - n 65557 0 - n 65557 0
    ~ & >= scan lo < eocd 0 {
        ? == ( __zip_rd_u32 p scan ) 0x06054b50 {
            : i clen ( __zip_rd_u16 p + scan 20 )
            ? == + + scan 22 clen n { = eocd scan } {}
        } {}
        = scan - scan 1
    }
    ? < eocd 0 { ^ @ !ZipArchive ZipErr { F ZipBadArchive } } {}
    : ~ i count ( __zip_rd_u16 p + eocd 10 )
    : ~ i cd_len ( __zip_rd_u32 p + eocd 12 )
    : ~ i cd_off ( __zip_rd_u32 p + eocd 16 )
    : ~ b zip64 F
    // 0xFFFF entries / 0xFFFFFFFF sizes or offsets ⇒ the real values live
    // in the ZIP64 end-of-central-directory record, found via the 20-byte
    // locator that sits immediately before the EOCD.
    ? | | == count 65535 == cd_off 4294967295 == cd_len 4294967295 {
        ? < eocd 20 { ^ @ !ZipArchive ZipErr { F ZipBadArchive } } {}
        : i loc - eocd 20
        ? != ( __zip_rd_u32 p loc ) 0x07064b50 { ^ @ !ZipArchive ZipErr { F ZipBadArchive } } {}
        : i e64 ( __zip_rd_u64 p + loc 8 )
        ? | | < e64 0 > + e64 56 n != ( __zip_rd_u32 p e64 ) 0x06064b50 {
            ^ @ !ZipArchive ZipErr { F ZipBadArchive }
        } {}
        = count ( __zip_rd_u64 p + e64 32 )
        = cd_len ( __zip_rd_u64 p + e64 40 )
        = cd_off ( __zip_rd_u64 p + e64 48 )
        = zip64 T
    } {}
    ? | | | < count 0 < cd_off 0 < cd_len 0 > + cd_off cd_len n {
        ^ @ !ZipArchive ZipErr { F ZipBadArchive }
    } {}
    // A record is ≥46 bytes, so the directory's own length bounds the
    // entry count — never allocate on a count the file merely claims.
    ? > * count 46 cd_len { ^ @ !ZipArchive ZipErr { F ZipBadArchive } } {}
    : ( Vec i ) ents ( vec_zeroed [i] * count 8 )
    : ( Vec i ) x64 ( vec_zeroed [i] 3 )
    : ~ i pos cd_off
    : ~ i e 0
    : ~ b bad F
    ~ & < e count ! bad {
        ? | > + pos 46 n != ( __zip_rd_u32 p pos ) 0x02014b50 { = bad T } {
            : i method ( __zip_rd_u16 p + pos 10 )
            : i crc ( __zip_rd_u32 p + pos 16 )
            : i csize32 ( __zip_rd_u32 p + pos 20 )
            : i usize32 ( __zip_rd_u32 p + pos 24 )
            : i nlen ( __zip_rd_u16 p + pos 28 )
            : i xlen ( __zip_rd_u16 p + pos 30 )
            : i clen ( __zip_rd_u16 p + pos 32 )
            : i lho32 ( __zip_rd_u32 p + pos 42 )
            ? > + + + pos 46 nlen + xlen clen n { = bad T } {
                : b ok64 ? zip64 ( __zip_zip64_extra p + + pos 46 nlen xlen csize32 usize32 lho32 x64 ) T
                ? ! ok64 { = bad T } {
                    : i csize ? zip64 ( vec_at [i] x64 0 ) csize32
                    : i usize ? zip64 ( vec_at [i] x64 1 ) usize32
                    : i lho ? zip64 ( vec_at [i] x64 2 ) lho32
                    ? | | | < csize 0 < usize 0 < lho 0 > + lho 30 n { = bad T } {
                        : i eoff * e 8
                        ( vec_put [i] ents + eoff 0 + pos 46 )  // name_off
                        ( vec_put [i] ents + eoff 1 nlen )
                        ( vec_put [i] ents + eoff 2 method )
                        ( vec_put [i] ents + eoff 3 csize )
                        ( vec_put [i] ents + eoff 4 usize )
                        ( vec_put [i] ents + eoff 5 lho )
                        ( vec_put [i] ents + eoff 6 crc )
                        = pos + + + pos 46 nlen + xlen clen
                        = e + e 1
                    }
                }
            }
        }
    }
    ? bad {
        ^ @ !ZipArchive ZipErr { F ZipBadArchive }
    } {}
    : b linked && >= count _ZIP_SCAN ( hash_untrusted_ready )
    ? linked { ( __zip_link p ents count ) } {}
    ^ @ !ZipArchive ZipErr { T @ ZipArchive { ( arc_new [ZipArchiveImpl] @ ZipArchiveImpl { count ents linked m } ) } }
}

@ zip_name_at ZipArchive a i idx → ?String {
    ? | < idx 0 >= idx ( zip_count a ) { ^ @ ?String { F } } {}
    : String nm ( string_new )
    ( string_push_window nm ( mapped_bytes . ( arc_get [ZipArchiveImpl] . a a ) src ) ( __zip_entry a idx 0 ) ( __zip_entry a idx 1 ) )
    ^ @ ?String { T nm }
}

@ zip_size_at ZipArchive a i idx → ?i {
    ? | < idx 0 >= idx ( zip_count a ) { ^ @ ?i { F } } {}
    ^ @ ?i { T ( __zip_entry a idx 4 ) }
}

@ zip_csize_at ZipArchive a i idx → ?i {
    ? | < idx 0 >= idx ( zip_count a ) { ^ @ ?i { F } } {}
    ^ @ ?i { T ( __zip_entry a idx 3 ) }
}

@ zip_method_at ZipArchive a i idx → ?i {
    ? | < idx 0 >= idx ( zip_count a ) { ^ @ ?i { F } } {}
    ^ @ ?i { T ( __zip_entry a idx 2 ) }
}

// Absolute offset of an entry's data bytes within the source, or -1.
// The local header's own name/extra lengths are authoritative here: a
// writer may pad the local extra differently from the central one.
@ zip_data_off ZipArchive a i idx → i {
    ? | < idx 0 >= idx ( zip_count a ) { ^ -1 } {}
    : ( Slice u ) p ( mapped_bytes . ( arc_get [ZipArchiveImpl] . a a ) src )
    : i n ( slice_len [u] p )
    : i lho ( __zip_entry a idx 5 )
    ? | > + lho 30 n != ( __zip_rd_u32 p lho ) 0x04034b50 { ^ -1 } {}
    : i doff + + + lho 30 ( __zip_rd_u16 p + lho 26 ) ( __zip_rd_u16 p + lho 28 )
    ? > + doff ( __zip_entry a idx 3 ) n { ^ -1 } {}
    ^ doff
}

// Put each of the `count` entries on its chain, from the last to the first, so
// that of two with one name the first is found. The hash is the process's own
// (std/hash_keyed.nu): who made the archive chose the names.
@ __zip_link ( Slice u ) p ( Vec i ) ents i count → v {
    : i mask ( __zip_mask count )
    : ~ i k count
    ~ > k 0 {
        = k - k 1
        : i at * k 8
        : i h ( hash_untrusted_bytes ( slice_window [u] p ( vec_at [i] ents at ) ( vec_at [i] ents + at 1 ) ) )
        : i head + * & h mask 8 7
        : i first ( vec_at [i] ents head )
        ( vec_put [i] ents head | & first -4294967296 + k 1 )
        ( vec_put [i] ents + at 7 | & ( vec_at [i] ents + at 7 ) 0xFFFFFFFF << & first 0xFFFFFFFF 32 )
    }
}

// The buckets of `n` entries, the largest power of two that is at most n, less
// one.
@ __zip_mask i n → i { ^ # i >> # u64 -1 + ( nurl_clz n ) 1 }

// Index of `name`, or -1. Names are compared as raw bytes.
@ zip_find ZipArchive a s name → i {
    : ( Slice u ) want ( slice_of_str name )
    : i nlen ( slice_len [u] want )
    : ( Slice u ) p ( mapped_bytes . ( arc_get [ZipArchiveImpl] . a a ) src )
    : i count ( zip_count a )
    ? . ( arc_get [ZipArchiveImpl] . a a ) linked {
        : ~ i at & ( __zip_entry a & ( hash_untrusted_bytes want ) ( __zip_mask count ) 7 ) 0xFFFFFFFF
        ~ != at 0 {
            : i e - at 1
            ? ( slice_bytes_eq ( slice_window [u] p ( __zip_entry a e 0 ) ( __zip_entry a e 1 ) ) want ) { ^ e } {}
            = at & >> ( __zip_entry a e 7 ) 32 0xFFFFFFFF
        }
        ^ -1
    } {}
    : ~ i e 0
    ~ < e count {
        ? == ( __zip_entry a e 1 ) nlen {
            ? ( slice_bytes_eq ( slice_window [u] p ( __zip_entry a e 0 ) nlen ) want ) { ^ e } {}
        } {}
        = e + e 1
    }
    ^ -1
}

@ zip_extract ZipArchive a i idx → !( Vec u ) ZipErr {
    ? | < idx 0 >= idx ( zip_count a ) { ^ @ !( Vec u ) ZipErr { F ZipNotFound } } {}
    : ( Slice u ) p ( mapped_bytes . ( arc_get [ZipArchiveImpl] . a a ) src )
    : i method ( __zip_entry a idx 2 )
    : i csize ( __zip_entry a idx 3 )
    : i usize ( __zip_entry a idx 4 )
    : i want_crc ( __zip_entry a idx 6 )
    // skip the LOCAL header (its name/extra lens can differ from CD's)
    : i doff ( zip_data_off a idx )
    ? < doff 0 { ^ @ !( Vec u ) ZipErr { F ZipBadArchive } } {}
    : ~ ? ( Vec u ) got @ ?( Vec u ) { F }
    ? == method 0 {
        = got @ ?( Vec u ) { T ( slice_to_vec [u] ( slice_window [u] p doff csize ) ) }
    } {
        ? == method 8 {
            = got ( __zip_inflate p doff csize usize )
        } { ^ @ !( Vec u ) ZipErr { F ZipUnsupported } }
    }
    ?? got {
        T out → {
            : i have_crc ( crc32 out )
            ? != have_crc want_crc {
                ^ @ !( Vec u ) ZipErr { F ZipCrc }
            } {}
            ^ @ !( Vec u ) ZipErr { T out }
        }
        F → { ^ @ !( Vec u ) ZipErr { F ZipInflate } }
    }
}

@ zip_extract_name ZipArchive a s name → !( Vec u ) ZipErr {
    : i idx ( zip_find a name )
    ? < idx 0 { ^ @ !( Vec u ) ZipErr { F ZipNotFound } } {}
    ^ ( zip_extract a idx )
}

// Let go of `a` now rather than at the end of its owner's scope.
@ zip_close sink ZipArchive a → v {}
