// stdlib/ext/tar.nu — USTAR (POSIX.1-1988) tar reader + writer.
//
// Pure NURL. The format is a sequence of 512-byte blocks: each member is
// one header block followed by ceil(size/512) zero-padded data blocks;
// the archive ends with two all-zero blocks. This is the keystone for
// the package registry — a published package is a `.tar.gz`: compose
// `tar_create` with `gzip_compress` (stdlib/ext/compress.nu) to pack, and
// `gzip_decompress` + `tar_parse` / `tar_unpack` to fetch+install.
//
// Surface:
//
//   ( tar_entry_file path data )   → TarEntry      regular-file member
//   ( tar_entry_dir  path )        → TarEntry      directory member
//   ( tar_entries_free entries )   → v             early release (optional)
//
//   ( tar_create entries )         → ! ( Vec u ) TarErr   entries → archive bytes
//   ( tar_parse  archive )         → ! ( Vec TarEntry ) TarErr   bytes → entries (in-memory)
//   ( tar_unpack_entries entries dest ) → ! i TarErr   validate and extract borrowed entries
//   ( tar_unpack archive dest )    → ! i TarErr     path-safe extract to disk (returns count)
//
//   …and a member at a time, for an archive that goes by in pieces:
//
//   ( tar_head path typeflag )     → TarHead        what a header says
//   ( tar_head_bytes head )        → ( Vec u )      its header; the member's `size` bytes follow,
//   ( tar_padding size )           → i              and so many zeros; TAR_END_BYTES zeros end it all
//   : ~ TarScan t ( tar_scan )
//   ( tar_scan_block t block )     → ! TarBlock TarErr   the 512 bytes where a header is due
//   ( tar_scan_more t data )       → ! v TarErr     the bytes of a TarMore
//   ( tar_name_ok name )           → b              whether the name stays under the destination
//
// Security (this parser consumes UNTRUSTED archives from the registry):
//
//   * `tar_unpack` rejects any member path that is absolute (`/…`) or
//     contains a `..` component → TarUnsafePath. All member paths and types
//     are validated before writing. Existing destination symlinks are not
//     protected against; use a fresh, exclusively owned destination.
//   * Only regular files (typeflag '0'/NUL) and directories ('5') are
//     extracted. Symlinks / hardlinks / device nodes are refused
//     (TarUnsupported) so a malicious archive can't plant a link that
//     later redirects a write outside the tree.
//   * Every header's checksum is verified before its fields are trusted
//     (TarBadChecksum), and a member whose declared size runs past the
//     end of the archive is TarTruncated.
//
// `tar_create` takes member paths that fit the 100-byte USTAR `name` field
// (TarPathTooLong), files and directories; uid/gid are written as 0; mode
// defaults to 0644 (files) / 0755 (dirs) when the entry carries 0.
// `tar_head_bytes` writes any name, as GNU tar does ('L' and 'K' members), any
// kind of member and any size. Reading takes the `prefix` field, GNU's long
// names and the pax records path, linkpath, size, mtime, uid, gid, uname and
// gname, of the next member ('x') and of all that follow ('g'). What is said of
// a member in more than one way counts in this order: 'x', 'g', GNU's long
// name, the header itself.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`

// ── Types ─────────────────────────────────────────────────────────────

: TarEntry {
    String path
    i mode
    i size
    i mtime
    i typeflag  // ASCII byte: 48 '0' = file, 53 '5' = dir
    ( Vec u ) data  // file contents; empty for a directory
}

: | TarErr {
    TarTruncated  // header or data block runs past the archive end
    TarBadHeader  // missing/!= "ustar" magic
    TarBadChecksum  // header checksum mismatch
    TarUnsafePath  // absolute path or `..` component on extract
    TarPathTooLong  // path does not fit the 100-byte USTAR name field
    TarUnsupported  // entry type is not a regular file or directory
    TarIoError  // filesystem failure during unpack
}

@ tar_err_name TarErr e → s {
    ^ ?? e {
        TarTruncated → `TarTruncated`
        TarBadHeader → `TarBadHeader`
        TarBadChecksum → `TarBadChecksum`
        TarUnsafePath → `TarUnsafePath`
        TarPathTooLong → `TarPathTooLong`
        TarUnsupported → `TarUnsupported`
        TarIoError → `TarIoError`
    }
}

// ── Entry constructors / lifecycle ────────────────────────────────────

@ tar_entry_file s path ( Vec u ) data → TarEntry {
    ^ @ TarEntry { ( string_from path ) 420 ( vec_len [u] data ) 0 48 data }
}

@ tar_entry_dir s path → TarEntry {
    ^ @ TarEntry { ( string_from path ) 493 0 0 53 ( vec_new [u] ) }
}

// Let go of `entries` now rather than at the end of its owner's scope (a
// TarEntry is a value holding a String and a Vec: the Vec drops them).
@ tar_entries_free sink ( Vec TarEntry ) entries → v {}

// ── Low-level byte helpers ────────────────────────────────────────────

// Append `n` zero bytes to `dst`.
@ __tar_zeros ( Vec u ) dst i n → v {
    : ~ i k 0
    ~ < k n {
        ( vec_push [u] dst # u 0 )
        = k + k 1
    }
}

// Write up to `maxlen` bytes of `str` into the header at `off` (buffer is
// pre-zeroed, so a shorter string is implicitly NUL-padded).
@ __tar_put_str * u p i off s str i maxlen → v {
    : i n ( nurl_str_len str )
    : i lim ? < n maxlen n maxlen
    : ~ i k 0
    ~ < k lim {
        = . p + off k # u ( nurl_str_at str n k )
        = k + k 1
    }
}

// Write `value` as a zero-padded octal number of exactly `ndigits` ASCII
// digits, low digit at off+ndigits-1. The field's terminator byte (NUL
// or space) is left as the pre-zeroed buffer holds.
@ __tar_put_octal * u p i off i value i ndigits → v {
    : ~ i v value
    : ~ i k - ndigits 1
    ~ >= k 0 {
        = . p + off k # u + 48 % v 8
        = v / v 8
        = k - k 1
    }
}

// Parse an octal field [off, off+len): skip leading spaces/NULs, then
// accumulate octal digits until the first non-digit.
@ __tar_read_octal * u p i off i len → i {
    : ~ i r 0
    : ~ i started 0
    : ~ i done 0
    : ~ i k 0
    ~ & == done 0 < k len {
        : i b # i . p + off k
        ? & >= b 48 <= b 55 {
            = r + * r 8 - b 48
            = started 1
        } {
            ? == started 1 { = done 1 } {}
        }
        = k + k 1
    }
    ^ r
}

// Read a NUL-terminated string field starting at absolute offset `pos`,
// at most `maxlen` bytes.
@ __tar_read_cstr * u p i pos i maxlen → String {
    : String out ( string_new )
    : ~ i k 0
    : ~ i done 0
    ~ & == done 0 < k maxlen {
        : i b # i . p + pos k
        ? == b 0 { = done 1 } {
            ( string_push_char out b )
            = k + k 1
        }
    }
    ^ out
}

// Reconstruct a member path: `name` (off 0, 100) joined under `prefix`
// (off 345, 155) with a '/' when prefix is non-empty (USTAR long-path).
@ __tar_read_path * u p i base → String {
    : String name ( __tar_read_cstr p + base 0 100 )
    : String prefix ( __tar_read_cstr p + base 345 155 )
    ? > ( string_len prefix ) 0 {
        : String full ( string_with_cap + + ( string_len prefix ) ( string_len name ) 2 )
        ( string_push_str full ( string_data prefix ) )
        ( string_push_char full 47 )
        ( string_push_str full ( string_data name ) )
        ^ full
    } {}
    ^ name
}

// Copy `len` bytes from `p[off..off+len)` into a fresh owned Vec.
@ __tar_slice * u p i off i len → ( Vec u ) {
    : i cap ? > len 0 len 1
    : ( Vec u ) out ( vec_with_cap [u] cap )
    : ~ i k 0
    ~ < k len {
        ( vec_push [u] out . p + off k )
        = k + k 1
    }
    ^ out
}

@ __tar_is_zero_block * u p i base → b {
    : ~ i k 0
    ~ < k 512 {
        ? != # i . p + base k 0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __tar_has_magic * u p i base → b {
    ^ & == # i . p + base 257 117 & == # i . p + base 258 115 & == # i . p + base 259 116 & == # i . p + base 260 97 == # i . p + base 261 114
}

// Verify the header checksum: sum of all 512 bytes with the 8 checksum
// bytes [148,156) counted as ASCII spaces, compared to the stored octal.
@ __tar_verify_chksum * u p i base → b {
    : i stored ( __tar_read_octal p + base 148 8 )
    : ~ i sum 0
    : ~ i k 0
    ~ < k 512 {
        ? & >= k 148 < k 156 {
            = sum + sum 32
        } {
            = sum + sum # i . p + base k
        }
        = k + k 1
    }
    ^ == sum stored
}

// ── Writer ────────────────────────────────────────────────────────────

// What a member's header says of it.
: TarHead {
    String path
    i typeflag  // ASCII byte: '0' file, '1' hard link, '2' symlink, '3' and '4' devices, '5' directory, '6' FIFO
    String link  // what a link of either kind points at
    i mode
    i size  // the bytes that follow; 0 but for a file
    i mtime
    i uid
    i gid
    String user
    String group
    b sparse  // its bytes are those of a file with holes, a map of them before the rest
}

@ tar_head s path i typeflag → TarHead {
    ^ @ TarHead { ( string_from path ) typeflag ( string_new ) ? == typeflag 53 493 420 0 0 0 0 ( string_new ) ( string_new ) F }
}

// The zeros that end an archive.
: i TAR_END_BYTES 1024

// How many zeros follow a member's `size` bytes.
@ tar_padding i size → i { ^ & - 0 size 511 }

// A number in `n` bytes: octal digits and a NUL, or, one that needs more, its
// bytes from the lowest up, the first one marked (GNU's form).
@ __tar_put_number * u p i off i value i n → v {
    ? & >= value 0 == 0 >> value * 3 - n 1 {
        ( __tar_put_octal p off value - n 1 )
        ^
    } {}
    : ~ i v value
    : ~ i k - n 1
    ~ >= k 0 {
        = . p + off k # u & v 255
        = v >> v 8
        = k - k 1
    }
    = . p off # u | # i . p off 128
}

// The largest owner that its eight bytes hold: a larger one goes into a pax record.
: i TAR_OWNER_MOST 4611686018427387903

// The 512 bytes of a header, its names cut where they do not fit.
@ __tar_block TarHead h → ( Vec u ) {
    : ( Vec u ) block ( vec_zeroed [u] 512 )
    : *u p ( vec_data [u] block )
    ( __tar_put_str p 0 ( string_data . h path ) 100 )
    ( __tar_put_number p 100 & . h mode 4095 8 )
    ( __tar_put_number p 108 ? > . h uid TAR_OWNER_MOST 0 . h uid 8 )
    ( __tar_put_number p 116 ? > . h gid TAR_OWNER_MOST 0 . h gid 8 )
    ( __tar_put_number p 124 . h size 12 )
    ( __tar_put_number p 136 . h mtime 12 )
    = . p 156 # u . h typeflag
    ( __tar_put_str p 157 ( string_data . h link ) 100 )
    ( __tar_put_str p 257 `ustar` 5 )  // magic (byte 262 stays NUL)
    = . p 263 # u 48  // version "00"
    = . p 264 # u 48
    ( __tar_put_str p 265 ( string_data . h user ) 31 )
    ( __tar_put_str p 297 ( string_data . h group ) 31 )
    // Checksum: chksum field as spaces, sum, then "%06o\0 ".
    : ~ i k 148
    ~ < k 156 { = . p k # u 32 = k + k 1 }
    : ~ i sum 0
    = k 0
    ~ < k 512 { = sum + sum # i . p k = k + k 1 }
    ( __tar_put_octal p 148 sum 6 )
    = . p 154 # u 0
    = . p 155 # u 32
    ^ block
}

// The header of `h`: 512 bytes, and before them, for a name or a link's target
// that does not fit in, a member that has it (GNU's `././@LongLink`); for an
// owner or a group, its name or its number, that does not, one with pax records.
@ tar_head_bytes TarHead h → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ( __tar_long_owner out h )
    ( __tar_long_name out . h link 75 )
    ( __tar_long_name out . h path 76 )
    ( bytes_extend_bytes out ( __tar_block h ) )
    ^ out
}

@ __tar_long_name ( Vec u ) out String name i typeflag → v {
    : i n ( string_len name )
    ? <= n 100 { ^ } {}
    : ~ TarHead h ( tar_head `././@LongLink` typeflag )
    = . h size + n 1
    ( bytes_extend_bytes out ( __tar_block h ) )
    ( bytes_extend_slice out ( string_bytes name ) )
    ( __tar_zeros out + 1 ( tar_padding + n 1 ) )
}

// (The two fields have 32 bytes, the last one a NUL.)
@ __tar_long_owner ( Vec u ) out TarHead h → v {
    : String records ( string_new )
    ? > ( string_len . h user ) 31 { ( __tar_record records `uname` . h user ) } {}
    ? > ( string_len . h group ) 31 { ( __tar_record records `gname` . h group ) } {}
    ? > . h uid TAR_OWNER_MOST { ( __tar_record records `uid` ( string_from ( nurl_str_int . h uid ) ) ) } {}
    ? > . h gid TAR_OWNER_MOST { ( __tar_record records `gid` ( string_from ( nurl_str_int . h gid ) ) ) } {}
    : i n ( string_len records )
    ? == n 0 { ^ } {}
    : ~ TarHead x ( tar_head `././@PaxHeader` 120 )
    = . x size n
    ( bytes_extend_bytes out ( __tar_block x ) )
    ( bytes_extend_slice out ( string_bytes records ) )
    ( __tar_zeros out ( tar_padding n ) )
}

// `LENGTH KEY=VALUE\n`: the length counts its own digits.
@ __tar_record String records s key String value → v {
    : i rest + + ( nurl_str_len key ) ( string_len value ) 3
    : ~ i n + rest 1
    ~ < n + rest ( nurl_str_len ( nurl_str_int n ) ) { = n + rest ( nurl_str_len ( nurl_str_int n ) ) }
    ( string_push_int records n )
    ( string_push_char records 32 )
    ( string_push_str records key )
    ( string_push_char records 61 )
    ( string_append records value )
    ( string_push_char records 10 )
}

// The header block of `e`.
@ __tar_build_header TarEntry e → ( Vec u ) {
    : b dir == . e typeflag 53
    : TarHead h @ TarHead { ( string_clone . e path ) ? dir 53 48 ( string_new ) ? > . e mode 0 . e mode ? dir 493 420 ? dir 0 ( vec_len [u] . e data ) . e mtime 0 0 ( string_new ) ( string_new ) F }
    ^ ( __tar_block h )
}

@ tar_create ( Vec TarEntry ) entries → !( Vec u ) TarErr {
    : ( Vec u ) out ( vec_new [u] )
    : i n ( vec_len [TarEntry] entries )
    : ~ i i 0
    ~ < i n {
        : ?TarEntry eo ( vec_get [TarEntry] entries i )
        ?? eo {
            T e → {
                ? > ( string_len . e path ) 100 {
                    ^ @ !( Vec u ) TarErr { F # TarErr TarPathTooLong }
                } {}
                : ( Vec u ) hdr ( __tar_build_header e )
                ( bytes_extend_bytes out hdr )
                : i is_dir ? == . e typeflag 53 1 0
                ? == is_dir 0 {
                    : i sz ( vec_len [u] . e data )
                    ( bytes_extend_bytes out . e data )
                    ( __tar_zeros out % - 512 % sz 512 512 )
                } {}
            }
            F → {}
        }
        = i + i 1
    }
    ( __tar_zeros out 1024 )  // two terminating zero blocks
    ^ @ !( Vec u ) TarErr { T out }
}

// ── Reader ────────────────────────────────────────────────────────────

@ tar_parse ( Vec u ) archive → !( Vec TarEntry ) TarErr {
    : ( Vec TarEntry ) out ( vec_new [TarEntry] )
    : *u p ( vec_data [u] archive )
    : i total ( vec_len [u] archive )
    : ~ i base 0
    : ~ i done 0
    ~ & == done 0 <= + base 512 total {
        ? ( __tar_is_zero_block p base ) {
            = done 1
        } {
            ? ! ( __tar_has_magic p base ) {
                ^ @ !( Vec TarEntry ) TarErr { F # TarErr TarBadHeader }
            } {}
            ? ! ( __tar_verify_chksum p base ) {
                ^ @ !( Vec TarEntry ) TarErr { F # TarErr TarBadChecksum }
            } {}
            : i size ( __tar_read_octal p + base 124 12 )
            : i dstart + base 512
            ? > + dstart size total {
                ^ @ !( Vec TarEntry ) TarErr { F # TarErr TarTruncated }
            } {}
            : i mode ( __tar_read_octal p + base 100 8 )
            : i mtime ( __tar_read_octal p + base 136 12 )
            : i tflag # i . p + base 156
            : String path ( __tar_read_path p base )
            : ( Vec u ) data ( __tar_slice p dstart size )
            ( vec_push [TarEntry] out @ TarEntry { path mode size mtime tflag data } )
            : i blocks / + size 511 512
            = base + dstart * blocks 512
        }
    }
    ^ @ !( Vec TarEntry ) TarErr { T out }
}

// ── A member at a time ────────────────────────────────────────────────

// What pax records say of a member, or of all that follow.
: TarSaid {
    ? String path
    ? String link
    ? i size
    ? i mtime
    ? i uid
    ? i gid
    ? String user
    ? String group
    b sparse
}

@ __tar_said → TarSaid { ^ @ TarSaid { @ ?String { F } @ ?String { F } @ ?i { F } @ ?i { F } @ ?i { F } @ ?i { F } @ ?String { F } @ ?String { F } F } }

// What the members before said of the next one ('L', 'K' and 'x') and of all of
// them ('g'): one for a whole archive.
: TarScan {
    i kind  // of the TarMore that is being read
    String path  // GNU's long names
    String link
    TarSaid next
    TarSaid all
}

@ tar_scan → TarScan { ^ @ TarScan { 0 ( string_new ) ( string_new ) ( __tar_said ) ( __tar_said ) } }

: | TarBlock {
    TarMember TarHead  // a member; its `size` bytes and their padding follow
    TarMore i  // so many bytes that belong to the next one's header, and their padding
    TarEnd  // the archive's end
}

// (No name is so long, and no archive makes a reader hold more.)
: i TAR_MORE_MOST 1048576
: i TAR_SIZE_MOST 9223372036854775296
: i TAR_LEAST - -9223372036854775807 1

// The 512 bytes where a header is due.
@ tar_scan_block inout TarScan t ( Slice u ) block → !TarBlock TarErr {
    ? != ( slice_len [u] block ) 512 { ^ @ !TarBlock TarErr { F # TarErr TarTruncated } } {}
    : *u p ( slice_data [u] block )
    ? ( __tar_is_zero_block p 0 ) { ^ @ !TarBlock TarErr { T @ TarBlock { TarEnd } } } {}
    ? ! ( __tar_has_magic p 0 ) { ^ @ !TarBlock TarErr { F # TarErr TarBadHeader } } {}
    ? ! ( __tar_verify_chksum p 0 ) { ^ @ !TarBlock TarErr { F # TarErr TarBadChecksum } } {}
    : i kind # i . p 156
    : i size ?? ( __tar_read_number p 124 12 ) { T n → n F _ → -1 }
    // (A size that its padding would take past the end of an `i` is none.)
    ? | < size 0 > size TAR_SIZE_MOST { ^ @ !TarBlock TarErr { F # TarErr TarBadHeader } } {}
    ? | | == kind 76 == kind 75 | == kind 120 == kind 103 {
        ? > size TAR_MORE_MOST { ^ @ !TarBlock TarErr { F # TarErr TarBadHeader } } {}
        = . t kind kind
        ^ @ !TarBlock TarErr { T @ TarBlock { TarMore size } }
    } {}
    : ~ TarHead h @ TarHead {
        ? > ( string_len . t path ) 0 ( string_clone . t path ) ? == # i . p 263 48 ( __tar_read_path p 0 ) ( __tar_read_cstr p 0 100 )
        ? | == kind 0 == kind 55 48 kind
        ? > ( string_len . t link ) 0 ( string_clone . t link ) ( __tar_read_cstr p 157 100 )
        & ?? ( __tar_read_number p 100 8 ) { T n → n F _ → 0 } 4095
        size
        0
        ?? ( __tar_read_number p 108 8 ) { T n → n F _ → 0 }
        ?? ( __tar_read_number p 116 8 ) { T n → n F _ → 0 }
        ( __tar_read_cstr p 265 32 )
        ( __tar_read_cstr p 297 32 )
        | == kind 83 | . . t all sparse . . t next sparse
    }
    ?? ( __tar_read_number p 136 12 ) { T n → { = . h mtime n } F _ → { ^ @ !TarBlock TarErr { F # TarErr TarBadHeader } } }
    ( __tar_apply h . t all )
    ( __tar_apply h . t next )
    // (Archives older than the flag '5' end a directory's name with a slash. Only
    // a file has bytes; what a link says of its size is its target's.)
    ? & == . h typeflag 48 != 0 ( nurl_str_ends ( string_data . h path ) `/` ) { = . h typeflag 53 } {}
    ? & >= . h typeflag 49 <= . h typeflag 54 { = . h size 0 } {}
    = . t path ( string_new )
    = . t link ( string_new )
    = . t next ( __tar_said )
    ^ @ !TarBlock TarErr { T @ TarBlock { TarMember h } }
}

@ __tar_apply inout TarHead h TarSaid said → v {
    ?? . said path { T x → { = . h path ( string_clone x ) } F _ → {} }
    ?? . said link { T x → { = . h link ( string_clone x ) } F _ → {} }
    ?? . said size { T x → { = . h size x } F _ → {} }
    ?? . said mtime { T x → { = . h mtime x } F _ → {} }
    ?? . said uid { T x → { = . h uid x } F _ → {} }
    ?? . said gid { T x → { = . h gid x } F _ → {} }
    ?? . said user { T x → { = . h user ( string_clone x ) } F _ → {} }
    ?? . said group { T x → { = . h group ( string_clone x ) } F _ → {} }
}

// Whether another block with a part of the map follows `block`: the header of a
// member of type 'S' (`head`), or such a block. They come before the member's bytes,
// and its size does not count them.
@ tar_sparse_more ( Slice u ) block b head → b { ^ != # i ( slice_at [u] block ? head 482 504 ) 0 }

// The bytes of the TarMore before.
@ tar_scan_more inout TarScan t ( Vec u ) data → !v TarErr {
    : i kind . t kind
    : *u p ( vec_data [u] data )
    : i n ( vec_len [u] data )
    ? == kind 76 { = . t path ( __tar_read_cstr p 0 n ) ^ @ !v TarErr { T 0 } } {}
    ? == kind 75 { = . t link ( __tar_read_cstr p 0 n ) ^ @ !v TarErr { T 0 } } {}
    : b ok ? == kind 103 ( __tar_records . t all data ) ( __tar_records . t next data )
    ^ ? ok @ !v TarErr { T 0 } @ !v TarErr { F # TarErr TarBadHeader }
}

// Records `LENGTH KEY=VALUE\n`, the length that of the whole record. F for what
// is none, and for a number that is not one: the size is where the next header
// is looked for.
@ __tar_records inout TarSaid said ( Vec u ) data → b {
    : i n ( vec_len [u] data )
    : ( Slice u ) all ( slice_from_vec [u] data )
    : ~ i at 0
    ~ < at n {
        : ~ i length 0
        : ~ i k at
        ~ & < k n & >= # i ( slice_at [u] all k ) 48 <= # i ( slice_at [u] all k ) 57 {
            = length + * length 10 - # i ( slice_at [u] all k ) 48
            ? > length n { ^ F } {}
            = k + k 1
        }
        ? | | < length 5 > length - n at | >= k n != # i ( slice_at [u] all k ) 32 { ^ F } {}
        ? | < - + at length k 2 != # i ( slice_at [u] all - + at length 1 ) 10 { ^ F } {}
        : ( Slice u ) record ( slice_window [u] all + k 1 - - + at length k 2 )
        : i eq ( slice_find_bytes record 0 ( slice_of_str `=` ) )
        ? < eq 0 { ^ F } {}
        ? ! ( __tar_said_of said ( slice_window [u] record 0 eq ) ( slice_window [u] record + eq 1 - ( slice_len [u] record ) + eq 1 ) ) { ^ F } {}
        = at + at length
    }
    ^ T
}

// One record. An empty value takes back what was said, but of a link's target and
// of the owners' names it says that there is none, over what the header has. (What
// GNU tar does.) F where the value is not one for this key.
@ __tar_said_of inout TarSaid said ( Slice u ) key ( Slice u ) value → b {
    ? ( slice_bytes_eq key ( slice_of_str `path` ) ) { = . said path ? == ( slice_len [u] value ) 0 @ ?String { F } ( __tar_text value ) ^ T } {}
    ? ( slice_bytes_eq key ( slice_of_str `linkpath` ) ) { = . said link ( __tar_text value ) ^ T } {}
    ? ( slice_bytes_eq key ( slice_of_str `uname` ) ) { = . said user ( __tar_text value ) ^ T } {}
    ? ( slice_bytes_eq key ( slice_of_str `gname` ) ) { = . said group ( __tar_text value ) ^ T } {}
    ? && >= ( slice_len [u] key ) 11 ( slice_bytes_eq ( slice_window [u] key 0 11 ) ( slice_of_str `GNU.sparse.` ) ) { = . said sparse T ^ T } {}
    : b size ( slice_bytes_eq key ( slice_of_str `size` ) )
    : b mtime ( slice_bytes_eq key ( slice_of_str `mtime` ) )
    : b uid ( slice_bytes_eq key ( slice_of_str `uid` ) )
    : b gid ( slice_bytes_eq key ( slice_of_str `gid` ) )
    ? ! | | size mtime | uid gid { ^ T } {}
    : ?i x ? == ( slice_len [u] value ) 0 @ ?i { F } ( __tar_decimal value mtime )
    ? & > ( slice_len [u] value ) 0 ?? x { T _ → F F _ → T } { ^ F } {}
    ? & size ?? x { T n → > n TAR_SIZE_MOST F _ → F } { ^ F } {}
    ? size { = . said size x } {}
    ? mtime { = . said mtime x } {}
    ? uid { = . said uid x } {}
    ? gid { = . said gid x } {}
    ^ T
}

@ __tar_text ( Slice u ) value → ?String {
    : String out ( string_new )
    ( string_push_window out value 0 ( slice_len [u] value ) )
    ^ @ ?String { T out }
}

// A decimal number that is all of `value` and none below zero; a `time` may be,
// and may have a fraction: it is the second that it lies in.
@ __tar_decimal ( Slice u ) value b time → ?i {
    : i n ( slice_len [u] value )
    : b minus & & time > n 0 == # i ( slice_at [u] value 0 ) 45
    : ~ i k ? minus 1 0
    : i first k
    // (Below zero, where there is one number more.)
    : ~ i x 0
    ~ & < k n & >= # i ( slice_at [u] value k ) 48 <= # i ( slice_at [u] value k ) 57 {
        : i digit - # i ( slice_at [u] value k ) 48
        ? | < x -922337203685477580 & == x -922337203685477580 > digit 8 { ^ @ ?i { F } } {}
        = x - * x 10 digit
        = k + k 1
    }
    ? == k first { ^ @ ?i { F } } {}
    : ~ b part F
    ? && time && < k n == # i ( slice_at [u] value k ) 46 {
        = k + k 1
        ~ & < k n & >= # i ( slice_at [u] value k ) 48 <= # i ( slice_at [u] value k ) 57 {
            ? != # i ( slice_at [u] value k ) 48 { = part T } {}
            = k + k 1
        }
    } {}
    ? < k n { ^ @ ?i { F } } {}
    ? == x TAR_LEAST { ^ ? & minus ! part @ ?i { T x } @ ?i { F } } {}
    ^ @ ?i { T ? minus - x ? part 1 0 - 0 x }
}

// A number in octal digits, or in GNU's form: the bytes of its two's complement
// from the highest down, bit 7 of the first one the mark and bit 6 the sign.
// None for one that is too large.
@ __tar_read_number * u p i off i len → ?i {
    : i first # i . p off
    ? < first 128 { ^ @ ?i { T ( __tar_read_octal p off len ) } } {}
    : ~ i v - & first 63 & first 64
    : ~ i k 1
    ~ < k len {
        ? | > v 36028797018963967 < v -36028797018963968 { ^ @ ?i { F } } {}
        = v + * v 256 # i . p + off k
        = k + k 1
    }
    ^ @ ?i { T v }
}

// Whether a member of this name lands under the directory it is unpacked to.
@ tar_name_ok s name → b { ^ ( __tar_path_safe ( string_from name ) ) }

// ── Path-safe extraction ──────────────────────────────────────────────

// A member's name stays under the directory it is unpacked to: the rule of
// `path_rel_ok`, one for every platform, and not empty. On Windows it is
// also a name the file then has.
@ __tar_path_safe String path → b {
    ? | == ( string_len path ) 0 ! ( path_rel_ok ( string_data path ) ) { ^ F } {}
    ^ | <= ( posix_const `O_BINARY` ) 0 ( __tar_name_kept ( string_data path ) )
}

// Windows drops a dot or blank that ends a segment and reads `a:b` as the
// stream b of the file a: such a member would land under another name, in
// the place of another member. "." and ".." are not names of files.
@ __tar_name_kept s p → b {
    : i n ( nurl_str_len p )
    : ~ i start 0
    : ~ i k 0
    ~ <= k n {
        : i c ? < k n ( nurl_str_at p n k ) 47
        ? == c 58 { ^ F } {}
        ? | == c 47 == c 92 {
            ? > k start {
                : i last ( nurl_str_at p n - k 1 )
                : b here & == - k start 1 == last 46
                ? & ! here | == last 46 == last 32 { ^ F } {}
            } {}
            = start + k 1
        } {}
        = k + k 1
    }
    ^ T
}

// Directory portion of `full` (everything before the last '/'), or "."
// when there is no separator.
@ __tar_parent_dir String full → String {
    : s d ( string_data full )
    : i n ( string_len full )
    : ~ i last -1
    : ~ i k 0
    ~ < k n {
        ? == ( nurl_str_at d n k ) 47 { = last k } {}
        = k + k 1
    }
    ? < last 0 { ^ ( string_from `.` ) } {}
    : String out ( string_with_cap + last 1 )
    : ~ i j 0
    ~ < j last {
        ( string_push_char out ( nurl_str_at d n j ) )
        = j + j 1
    }
    ^ out
}

@ __tar_join s dir String rel → String {
    : String out ( string_with_cap + + ( nurl_str_len dir ) ( string_len rel ) 2 )
    ( string_push_str out dir )
    ( string_push_char out 47 )
    ( string_push_str out ( string_data rel ) )
    ^ out
}

// Extract `archive` under `dest`. Returns the number of members written.
// Rejects unsafe paths and non-file/dir members (see the security note
// in the module header).
@ tar_unpack ( Vec u ) archive s dest → !i TarErr {
    ?? ( tar_parse archive ) {
        F e → { ^ @ !i TarErr { F e } }
        T entries → {
            : !i TarErr result ( tar_unpack_entries entries dest )
            ^ result
        }
    }
}

// Borrow already parsed entries so package metadata can be checked before
// extraction without parsing/copying the complete archive a second time.
// Validate all paths and types before the first filesystem mutation.
@ tar_unpack_entries ( Vec TarEntry ) entries s dest → !i TarErr {
    : i total ( vec_len [TarEntry] entries )
    : ~ i index 0
    ~ < index total {
        ?? ( vec_get [TarEntry] entries index ) {
            T entry → {
                ? ! ( __tar_path_safe . entry path ) { ^ @ !i TarErr { F TarUnsafePath } } {}
                : i kind . entry typeflag
                ? ! | == kind 53 | == kind 48 == kind 0 { ^ @ !i TarErr { F TarUnsupported } } {}
            }
            F _ → {}
        }
        = index + index 1
    }
    : ~ i count 0
    : ~ i k 0
    ~ < k total {
        ?? ( vec_get [TarEntry] entries k ) {
            F _ → {}
            T entry → {
                : String full ( __tar_join dest . entry path )
                : ~ b ok T
                ? == . entry typeflag 53 {
                    ?? ( dir_create_all ( string_data full ) ) { T _ → {} F _ → { = ok F } }
                } {
                    : String parent ( __tar_parent_dir full )
                    ?? ( dir_create_all ( string_data parent ) ) {
                        T _ → {
                            ?? ( write_file_bytes ( string_data full ) . entry data ) { T _ → {} F _ → { = ok F } }
                        }
                        F _ → { = ok F }
                    }
                }
                ? ! ok { ^ @ !i TarErr { F TarIoError } } {}
                = count + count 1
            }
        }
        = k + k 1
    }
    ^ @ !i TarErr { T count }
}
