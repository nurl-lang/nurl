// packages/video/src/source.nu — where a container's bytes come from.
//
// A demuxer reads at offsets and never asks for the whole file: a file on
// disk or bytes in memory today, anything that answers `vid_source_read` later.
//
// A VidSource answers with what it has: fewer bytes than asked for only at
// its end.
//
// A VidPager is a demuxer's window on a source for reading tables and headers:
// one page of it in memory, moved where the next read falls. Numbers past
// the end read as 0, so a parser checks its bounds once, against the size
// it was told, not at every field.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/pfile.nu`
$ `err.nu`

% VidSource [T] : Send Sync {
    @ vid_source_size T self → i
    // Up to dst's length from `off` on; how many it was.
    @ vid_source_read T self ( Slice u ) dst i off → !i VideoErr
}

: VidFileSource { PFile file i size }

% VidSource VidFileSource {
    @ vid_source_size VidFileSource self → i { ^ . self size }
    @ vid_source_read VidFileSource self ( Slice u ) dst i off → !i VideoErr {
        ?? ( pfile_read_at . self file dst off ) {
            T n → { ^ @ !i VideoErr { T n } }
            F e → { ^ @ !i VideoErr { F ( vid_err_io `cannot read the video` e ) } }
        }
    }
}

: VidBytesSource { ( Arc ( Vec u ) ) data }

% VidSource VidBytesSource {
    @ vid_source_size VidBytesSource self → i { ^ ( vec_len [u] ( arc_get [( Vec u )] . self data ) ) }
    @ vid_source_read VidBytesSource self ( Slice u ) dst i off → !i VideoErr {
        : ( Slice u ) all ( slice_from_vec [u] ( arc_get [( Vec u )] . self data ) )
        : i left - ( slice_len [u] all ) off
        ? | < off 0 <= left 0 { ^ @ !i VideoErr { T 0 } } {}
        : i n ? < left ( slice_len [u] dst ) left ( slice_len [u] dst )
        ^ @ !i VideoErr { T ( slice_copy [u] dst ( slice_window [u] all off n ) ) }
    }
}

// The file at `path`, open for as long as something reads it.
@ vid_source_file s path → !

% VidSource VideoErr {
    ?? ( pfile_open path PFILE_READ ) {
        F e → { ^ @ !% VidSource VideoErr { F ( vid_err_io `cannot open the video` e ) } }
        T f → {
            ?? ( pfile_size f ) {
                F e → { ^ @ !% VidSource VideoErr { F ( vid_err_io `cannot read the video` e ) } }
                T n → { ^ @ !% VidSource VideoErr { T ( dyn VidSource @ VidFileSource { f n } ) } }
            }
        }
    }
}

// A video already in memory.
@ vid_source_bytes sink ( Vec u ) data → %VidSource { ^ ( dyn VidSource @ VidBytesSource { ( arc_new [( Vec u )] data ) } ) }

// Exactly `n` bytes at `off`, or an error that says the file is short. The
// caller has checked `n` against the source's size, so nothing is allocated
// for bytes that are not there.
@ vid_source_take %VidSource src i off i n → !( Vec u ) VideoErr {
    ? | | < off 0 < n 0 > n - ( vid_source_size src ) off { ^ @ !( Vec u ) VideoErr { F ( vid_err_damaged `the file ends before the data it announces` ) } } {}
    : ( Vec u ) out ( vec_zeroed [u] n )
    : i got \ ( vid_source_read src ( slice_from_vec [u] out ) off )
    ? < got n { ^ @ !( Vec u ) VideoErr { F ( vid_err_damaged `the file ends before the data it announces` ) } } {}
    ^ @ !( Vec u ) VideoErr { T out }
}

// ── A window on a source ────────────────────────────────────────────

: i VID_PAGE 4096

: VidPager {
    ( Vec u ) page
    i at  // where the page starts in the source
    i have  // bytes of it that are there
    b failed  // a read failed or fell short: what was read since is zeros
}

@ vid_pager_new → VidPager { ^ @ VidPager { ( vec_zeroed [u] VID_PAGE ) 0 0 F } }

// Bring [off, off + n) into the page, n at most a quarter of one.
@ __pager_move inout VidPager p %VidSource src i off → v {
    // a little before it too: a cursor that steps back stays in the page
    : i from ? < off 64 0 - off 64
    = . p at from
    = . p have 0
    : i left - ( vid_source_size src ) from
    ?? ( vid_source_read src ( slice_from_vec [u] . p page ) from ) {
        T n → {
            = . p have n
            // a file that became shorter since it was opened
            ? < n ? < left VID_PAGE left VID_PAGE { = . p failed T } {}
        }
        F _ → { = . p failed T }
    }
}

// Forget that a read failed, and what was read: the place it is asked for
// next may well be there.
@ vid_pager_retry inout VidPager p → v {
    ? . p failed {
        = . p failed F
        = . p at 0
        = . p have 0
    } {}
}

// The byte at `off` of the page's view, 0 past the source's end.
@ __pager_want inout VidPager p %VidSource src i off i n → i {
    : i rel - off . p at
    ? & >= rel 0 <= + rel n . p have { ^ rel } {}
    // At the source's end the page is short and stays so.
    ? & & >= rel 0 < . p have VID_PAGE & > . p have 0 <= rel - VID_PAGE n { ^ rel } {}
    ? < off 0 { ^ VID_PAGE } {}
    ( __pager_move p src off )
    ^ - off . p at
}

@ __pager_byte VidPager p i rel → i {
    ? | < rel 0 >= rel . p have { ^ 0 } {}
    ^ # i ( vec_at [u] . p page rel )
}

// Big-endian numbers (MP4, Matroska) and little-endian ones (AVI) at `off`.
@ vid_pager_u8 inout VidPager p %VidSource src i off → i { ^ ( __pager_byte p ( __pager_want p src off 1 ) ) }

@ vid_pager_u16be inout VidPager p %VidSource src i off → i {
    : i r ( __pager_want p src off 2 )
    ^ | << ( __pager_byte p r ) 8 ( __pager_byte p + r 1 )
}

@ vid_pager_u32be inout VidPager p %VidSource src i off → i {
    : i r ( __pager_want p src off 4 )
    ^ | | << ( __pager_byte p r ) 24 << ( __pager_byte p + r 1 ) 16 | << ( __pager_byte p + r 2 ) 8 ( __pager_byte p + r 3 )
}

// The 64 bits as a signed number.
@ vid_pager_u64be inout VidPager p %VidSource src i off → i {
    : i hi ( vid_pager_u32be p src off )
    ^ | << hi 32 ( vid_pager_u32be p src + off 4 )
}

@ vid_pager_u16le inout VidPager p %VidSource src i off → i {
    : i r ( __pager_want p src off 2 )
    ^ | ( __pager_byte p r ) << ( __pager_byte p + r 1 ) 8
}

@ vid_pager_u32le inout VidPager p %VidSource src i off → i {
    : i r ( __pager_want p src off 4 )
    ^ | | ( __pager_byte p r ) << ( __pager_byte p + r 1 ) 8 | << ( __pager_byte p + r 2 ) 16 << ( __pager_byte p + r 3 ) 24
}

// ── Numbers in bytes already read ───────────────────────────────────

// 0 past the end, as the pager's.
@ _vd_be16 ( Slice u ) d i p → i { ^ | << ( slice_byte d p ) 8 ( slice_byte d + p 1 ) }

@ _vd_be24 ( Slice u ) d i p → i { ^ | << ( _vd_be16 d p ) 8 ( slice_byte d + p 2 ) }

@ _vd_be32 ( Slice u ) d i p → i { ^ | << ( _vd_be16 d p ) 16 ( _vd_be16 d + p 2 ) }

@ _vd_be64 ( Slice u ) d i p → i { ^ | << ( _vd_be32 d p ) 32 ( _vd_be32 d + p 4 ) }

@ _vd_le16 ( Slice u ) d i p → i { ^ | ( slice_byte d p ) << ( slice_byte d + p 1 ) 8 }

@ _vd_le32 ( Slice u ) d i p → i { ^ | ( _vd_le16 d p ) << ( _vd_le16 d + p 2 ) 16 }

// The low 32 bits of `x` as a signed number.
@ _vd_sign32 i x → i { ^ - ^^ & x 4294967295 2147483648 2147483648 }

@ _vd_sign16 i x → i { ^ - ^^ & x 65535 32768 32768 }

// Four characters as the number be32 reads them as.
@ _vd_fourcc s text → i { ^ ( _vd_be32 ( slice_of_str text ) 0 ) }

// …and back, for an error message: anything unprintable as a dot.
@ _vd_fourcc_text i c → String {
    : String t ( string_new )
    : ~ i k 24
    ~ >= k 0 {
        : i x & >> c k 255
        ( string_push_char t ? | < x 32 > x 126 46 x )
        = k - k 8
    }
    ^ t
}
