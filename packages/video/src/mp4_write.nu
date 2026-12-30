// packages/video/src/mp4_write.nu — MP4's boxes around Motion JPEG: `ftyp`,
// the pictures in one `mdat`, then `moov` with the tables. A .mov has
// QuickTime's own name for the codec, `jpeg`; an .mp4 the one of MPEG-4.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `timebase.nu`
$ `avi_write.nu`

// Where the size of the pictures is written, and where they begin: behind
// `ftyp`, in a box whose size has 64 bits.
: i _VD_MP4_SIZE_AT 40

: i _VD_MP4_DATA_AT 48

// So many pictures lie together: what a player finds with one offset.
: i __MW_CHUNK 16

@ _vd_32 ( Vec u ) v i x → v { ( bytes_push_u32_be v # u32 x ) }

@ _vd_16 ( Vec u ) v i x → v { ( bytes_push_u16_be v # u16 x ) }

@ _vd_zeros ( Vec u ) v i n → v { : ~ i k 0 ~ < k n { ( vec_push [u] v 0 ) = k + k 1 } }

// A box around `body`.
@ _vd_box s name ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] + 8 ( vec_len [u] body ) )
    ( _vd_32 v + 8 ( vec_len [u] body ) )
    ( bytes_extend_str v name )
    ( bytes_extend_bytes v body )
    ^ v
}

// The same with a version and flags in front.
@ _vd_full s name i version i flags ( Vec u ) body → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] + 4 ( vec_len [u] body ) )
    ( _vd_32 v | << version 24 flags )
    ( bytes_extend_bytes v body )
    ^ ( _vd_box name v )
}

@ _vd_mp4_size i bytes → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] 8 )
    ( bytes_push_u64_be v # u64 + 16 bytes )
    ^ v
}

@ _vd_mp4_head VidOut o → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] _VD_MP4_DATA_AT )
    ( _vd_32 v 24 )
    ( bytes_extend_str v ? . o mov `ftypqt  ` `ftypisom` )
    ( _vd_32 v 512 )
    ( bytes_extend_str v ? . o mov `qt  qt  ` `isommp41` )
    ( _vd_32 v 8 ) ( bytes_extend_str v `free` )
    ( _vd_32 v 1 ) ( bytes_extend_str v `mdat` )
    ( bytes_extend_bytes v ( _vd_mp4_size 0 ) )
    ^ v
}

@ _vd_matrix ( Vec u ) v → v {
    ( _vd_32 v 65536 ) ( _vd_zeros v 12 )
    ( _vd_32 v 65536 ) ( _vd_zeros v 12 )
    ( _vd_32 v 1073741824 )
}

// How the pictures are coded: the sample entry.
@ __mw_entry VidOut o → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ( _vd_zeros v 6 ) ( _vd_16 v 1 )
    ( _vd_zeros v 16 )
    ( _vd_16 v . o w ) ( _vd_16 v . o h )
    ( _vd_32 v 4718592 ) ( _vd_32 v 4718592 )  // 72 dots an inch
    ( _vd_zeros v 4 ) ( _vd_16 v 1 )
    ( _vd_zeros v 32 )
    ( _vd_16 v 24 ) ( _vd_16 v 65535 )
    ? . o mov { ^ ( _vd_box `jpeg` v ) } {}
    // MPEG-4's descriptors: object type 0x6C is JPEG, stream type 4 a picture
    : ( Vec u ) d ( vec_new [u] )
    ( vec_push [u] d 3 ) ( vec_push [u] d 21 ) ( _vd_16 d 1 ) ( vec_push [u] d 0 )
    ( vec_push [u] d 4 ) ( vec_push [u] d 13 ) ( vec_push [u] d 108 ) ( vec_push [u] d 17 )
    ( _vd_zeros d 11 )
    ( vec_push [u] d 6 ) ( vec_push [u] d 1 ) ( vec_push [u] d 2 )
    ( bytes_extend_bytes v ( _vd_full `esds` 0 0 d ) )
    ^ ( _vd_box `mp4v` v )
}

// Which picture lasts how long, how large each is, and where they are.
@ __mw_tables VidOut o → ( Vec u ) {
    : i n ( vec_len [i32] . o sizes )
    : ( Vec u ) all ( vec_new [u] )
    : ( Vec u ) stsd ( vec_new [u] )
    ( _vd_32 stsd 1 )
    ( bytes_extend_bytes stsd ( __mw_entry o ) )
    ( bytes_extend_bytes all ( _vd_full `stsd` 0 0 stsd ) )
    // runs of pictures that last equally long
    : ( Vec u ) runs ( vec_new [u] )
    : ~ i count 0
    : ~ i k 0
    ~ < k n {
        : i32 hold ( vec_at [i32] . o holds k )
        : ~ i m k
        ~ & < m n == ( vec_at [i32] . o holds m ) hold { = m + m 1 }
        ( _vd_32 runs - m k )
        ( _vd_32 runs * # i hold . . o tick num )
        = count + count 1
        = k m
    }
    : ( Vec u ) stts ( vec_new [u] )
    ( _vd_32 stts count )
    ( bytes_extend_bytes stts runs )
    ( bytes_extend_bytes all ( _vd_full `stts` 0 0 stts ) )
    // full chunks, and what is left over
    : i full / n __MW_CHUNK
    : i rest % n __MW_CHUNK
    : ( Vec u ) stsc ( vec_new [u] )
    ( _vd_32 stsc + ? > full 0 1 0 ? > rest 0 1 0 )
    ? > full 0 { ( _vd_32 stsc 1 ) ( _vd_32 stsc __MW_CHUNK ) ( _vd_32 stsc 1 ) } {}
    ? > rest 0 { ( _vd_32 stsc + full 1 ) ( _vd_32 stsc rest ) ( _vd_32 stsc 1 ) } {}
    ( bytes_extend_bytes all ( _vd_full `stsc` 0 0 stsc ) )
    : ( Vec u ) stsz ( vec_with_cap [u] + 8 * 4 n )
    ( _vd_32 stsz 0 ) ( _vd_32 stsz n )
    : ( Vec u ) co64 ( vec_new [u] )
    ( _vd_32 co64 + full ? > rest 0 1 0 )
    : ~ i at _VD_MP4_DATA_AT
    = k 0
    ~ < k n {
        ? == 0 % k __MW_CHUNK { ( bytes_push_u64_be co64 # u64 at ) } {}
        : i size # i ( vec_at [i32] . o sizes k )
        ( _vd_32 stsz size )
        = at + at size
        = k + k 1
    }
    ( bytes_extend_bytes all ( _vd_full `stsz` 0 0 stsz ) )
    ( bytes_extend_bytes all ( _vd_full `co64` 0 0 co64 ) )
    ^ ( _vd_box `stbl` all )
}

// The `moov` box: one track of pictures.
@ _vd_mp4_tail VidOut o → ( Vec u ) {
    : ~ i slots 0
    : ~ i k 0
    ~ < k ( vec_len [i32] . o holds ) { = slots + slots # i ( vec_at [i32] . o holds k ) = k + k 1 }
    // in ticks of the track, and in thousandths of a second
    : i ticks * slots . . o tick num
    : i ms ( vid_ts_rescale slots . o tick ( vid_timebase 1 1000 ) )
    : ( Vec u ) mvhd ( vec_new [u] )
    ( _vd_zeros mvhd 16 ) ( _vd_32 mvhd 1000 ) ( bytes_push_u64_be mvhd # u64 ms )
    ( _vd_32 mvhd 65536 ) ( _vd_16 mvhd 256 ) ( _vd_zeros mvhd 10 )
    ( _vd_matrix mvhd ) ( _vd_zeros mvhd 24 ) ( _vd_32 mvhd 2 )
    : ( Vec u ) tkhd ( vec_new [u] )
    ( _vd_zeros tkhd 16 ) ( _vd_32 tkhd 1 ) ( _vd_zeros tkhd 4 ) ( bytes_push_u64_be tkhd # u64 ms )
    ( _vd_zeros tkhd 16 ) ( _vd_matrix tkhd )
    ( _vd_32 tkhd * 65536 . o w ) ( _vd_32 tkhd * 65536 . o h )
    : ( Vec u ) mdhd ( vec_new [u] )
    ( _vd_zeros mdhd 16 ) ( _vd_32 mdhd . . o tick den ) ( bytes_push_u64_be mdhd # u64 ticks )
    ( _vd_16 mdhd 21956 ) ( _vd_zeros mdhd 2 )  // in no language
    : ( Vec u ) hdlr ( vec_new [u] )
    ? . o mov { ( bytes_extend_str hdlr `mhlr` ) } { ( _vd_zeros hdlr 4 ) }
    ( bytes_extend_str hdlr `vide` ) ( _vd_zeros hdlr 13 )
    : ( Vec u ) dref ( vec_new [u] )
    ( _vd_32 dref 1 ) ( bytes_extend_bytes dref ( _vd_full `url ` 0 1 ( vec_new [u] ) ) )
    : ( Vec u ) minf ( vec_new [u] )
    ( bytes_extend_bytes minf ( _vd_full `vmhd` 0 1 ( vec_zeroed [u] 8 ) ) )
    ( bytes_extend_bytes minf ( _vd_box `dinf` ( _vd_full `dref` 0 0 dref ) ) )
    ( bytes_extend_bytes minf ( __mw_tables o ) )
    : ( Vec u ) mdia ( _vd_full `mdhd` 1 0 mdhd )
    ( bytes_extend_bytes mdia ( _vd_full `hdlr` 0 0 hdlr ) )
    ( bytes_extend_bytes mdia ( _vd_box `minf` minf ) )
    : ( Vec u ) trak ( _vd_full `tkhd` 1 3 tkhd )
    ( bytes_extend_bytes trak ( _vd_box `mdia` mdia ) )
    : ( Vec u ) moov ( _vd_full `mvhd` 1 0 mvhd )
    ( bytes_extend_bytes moov ( _vd_box `trak` trak ) )
    ^ ( _vd_box `moov` moov )
}
