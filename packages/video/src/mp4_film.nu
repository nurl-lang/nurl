// packages/video/src/mp4_film.nu — MP4's boxes around H.264 and AAC: `ftyp`,
// `moov` with the tables, then the samples in one `mdat`, pictures and sound
// by turns. With the tables in front a player can begin before it has the
// whole file.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `timebase.nu`
$ `mp4_write.nu`

// One track: its samples, and how they are put into chunks.
: VidTrack {
    b sound
    ( Vec u ) entry  // how they are coded: the sample entry
    i scale  // ticks a second
    i each  // …that a sample lasts
    ( Vec i32 ) sizes
    ( Vec i32 ) shifts  // by how many samples each is shown later than decoded; empty for none
    ( Vec i ) keys  // the samples decoding can begin at, from 0 on; empty for all
    ( Vec i32 ) chunks  // samples in each chunk
    ( Vec i ) places  // where those begin in `mdat`
    i skip  // ticks at the start that are not shown
    i shown  // ticks that are
    i w
    i h
}

// How the pictures are coded; `setup` is what an avcC box holds.
@ _vd_avc_entry i w i h ( Vec u ) setup → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ( _vd_zeros v 6 ) ( _vd_16 v 1 )
    ( _vd_zeros v 16 )
    ( _vd_16 v w ) ( _vd_16 v h )
    ( _vd_32 v 4718592 ) ( _vd_32 v 4718592 )
    ( _vd_zeros v 4 ) ( _vd_16 v 1 )
    ( _vd_zeros v 32 )
    ( _vd_16 v 24 ) ( _vd_16 v 65535 )
    ( bytes_extend_bytes v ( _vd_box `avcC` setup ) )
    // BT.709, limited range
    : ( Vec u ) colr ( vec_new [u] )
    ( bytes_extend_str colr `nclx` )
    ( _vd_16 colr 1 ) ( _vd_16 colr 1 ) ( _vd_16 colr 1 ) ( vec_push [u] colr 0 )
    ( bytes_extend_bytes v ( _vd_box `colr` colr ) )
    : ( Vec u ) pasp ( vec_new [u] )
    ( _vd_32 pasp 1 ) ( _vd_32 pasp 1 )
    ( bytes_extend_bytes v ( _vd_box `pasp` pasp ) )
    ^ ( _vd_box `avc1` v )
}

// How the sound is; `setup` is its AudioSpecificConfig.
@ _vd_aac_entry i rate i channels i bits_a_second ( Vec u ) setup → ( Vec u ) {
    : i n ( vec_len [u] setup )
    : ( Vec u ) d ( vec_new [u] )
    ( vec_push [u] d 3 ) ( vec_push [u] d # u + 23 n ) ( _vd_16 d 2 ) ( vec_push [u] d 0 )
    ( vec_push [u] d 4 ) ( vec_push [u] d # u + 15 n ) ( vec_push [u] d 64 ) ( vec_push [u] d 21 )
    ( _vd_zeros d 3 ) ( _vd_32 d bits_a_second ) ( _vd_32 d bits_a_second )
    ( vec_push [u] d 5 ) ( vec_push [u] d # u n ) ( bytes_extend_bytes d setup )
    ( vec_push [u] d 6 ) ( vec_push [u] d 1 ) ( vec_push [u] d 2 )
    : ( Vec u ) v ( vec_new [u] )
    ( _vd_zeros v 6 ) ( _vd_16 v 1 ) ( _vd_zeros v 8 )
    ( _vd_16 v channels ) ( _vd_16 v 16 ) ( _vd_zeros v 4 )
    ( _vd_32 v * rate 65536 )
    ( bytes_extend_bytes v ( _vd_full `esds` 0 0 d ) )
    ^ ( _vd_box `mp4a` v )
}

// A table of `n` entries, given as the bytes behind their number.
@ __mf_table s name i n ( Vec u ) entries → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] + 4 ( vec_len [u] entries ) )
    ( _vd_32 v n )
    ( bytes_extend_bytes v entries )
    ^ ( _vd_full name 0 0 v )
}

// Runs of samples that are shown equally late.
@ __mf_ctts VidTrack t → ( Vec u ) {
    : ( Vec u ) runs ( vec_new [u] )
    : i n ( vec_len [i32] . t shifts )
    : ~ i count 0
    : ~ i k 0
    ~ < k n {
        : i32 one ( vec_at [i32] . t shifts k )
        : ~ i m k
        ~ & < m n == ( vec_at [i32] . t shifts m ) one { = m + m 1 }
        ( _vd_32 runs - m k ) ( _vd_32 runs * # i one . t each )
        = count + count 1
        = k m
    }
    ^ ( __mf_table `ctts` count runs )
}

// Runs of chunks that hold equally many samples.
@ __mf_stsc VidTrack t → ( Vec u ) {
    : ( Vec u ) runs ( vec_new [u] )
    : ~ i count 0
    : ~ i last -1
    : ~ i k 0
    ~ < k ( vec_len [i32] . t chunks ) {
        : i one # i ( vec_at [i32] . t chunks k )
        ? != one last {
            ( _vd_32 runs + k 1 ) ( _vd_32 runs one ) ( _vd_32 runs 1 )
            = count + count 1
            = last one
        } {}
        = k + k 1
    }
    ^ ( __mf_table `stsc` count runs )
}

// `base` is where `mdat`'s samples begin in the file; `wide`: that takes 64
// bits.
@ __mf_stbl VidTrack t i base b wide → ( Vec u ) {
    : i n ( vec_len [i32] . t sizes )
    : ( Vec u ) all ( vec_new [u] )
    ( bytes_extend_bytes all ( __mf_table `stsd` 1 . t entry ) )
    : ( Vec u ) stts ( vec_new [u] )
    ( _vd_32 stts n ) ( _vd_32 stts . t each )
    ( bytes_extend_bytes all ( __mf_table `stts` 1 stts ) )
    ? > ( vec_len [i] . t keys ) 0 {
        : ( Vec u ) stss ( vec_new [u] )
        ~ k . t keys { ( _vd_32 stss + k 1 ) }
        ( bytes_extend_bytes all ( __mf_table `stss` ( vec_len [i] . t keys ) stss ) )
    } {}
    ? > ( vec_len [i32] . t shifts ) 0 { ( bytes_extend_bytes all ( __mf_ctts t ) ) } {}
    ( bytes_extend_bytes all ( __mf_stsc t ) )
    : ( Vec u ) stsz ( vec_with_cap [u] + 4 * 4 n )
    ( _vd_32 stsz 0 ) ( _vd_32 stsz n )
    ~ size . t sizes { ( _vd_32 stsz # i size ) }
    ( bytes_extend_bytes all ( _vd_full `stsz` 0 0 stsz ) )
    : ( Vec u ) places ( vec_new [u] )
    ~ at . t places { ? wide { ( bytes_push_u64_be places # u64 + base at ) } { ( _vd_32 places + base at ) } }
    ( bytes_extend_bytes all ( __mf_table ? wide `co64` `stco` ( vec_len [i] . t places ) places ) )
    ^ ( _vd_box `stbl` all )
}

@ __mf_trak VidTrack t i id i scale i base b wide → ( Vec u ) {
    : VidTimebase film ( vid_timebase 1 scale )
    : i lasts ( vid_ts_rescale . t shown @ VidTimebase { 1 . t scale } film )
    : ( Vec u ) tkhd ( vec_new [u] )
    ( _vd_zeros tkhd 16 ) ( _vd_32 tkhd id ) ( _vd_zeros tkhd 4 ) ( bytes_push_u64_be tkhd # u64 lasts )
    ( _vd_zeros tkhd 12 ) ( _vd_16 tkhd ? . t sound 256 0 ) ( _vd_zeros tkhd 2 )
    ( _vd_matrix tkhd )
    ( _vd_32 tkhd * 65536 . t w ) ( _vd_32 tkhd * 65536 . t h )
    // what is shown of it, in the film's ticks and from which of its own on
    : ( Vec u ) elst ( vec_new [u] )
    ( _vd_32 elst 1 )
    ( bytes_push_u64_be elst # u64 lasts ) ( bytes_push_u64_be elst # u64 . t skip ) ( _vd_32 elst 65536 )
    : ( Vec u ) mdhd ( vec_new [u] )
    ( _vd_zeros mdhd 16 ) ( _vd_32 mdhd . t scale ) ( bytes_push_u64_be mdhd # u64 * . t each ( vec_len [i32] . t sizes ) )
    ( _vd_16 mdhd 21956 ) ( _vd_zeros mdhd 2 )  // in no language
    : ( Vec u ) hdlr ( vec_new [u] )
    ( _vd_zeros hdlr 4 ) ( bytes_extend_str hdlr ? . t sound `soun` `vide` ) ( _vd_zeros hdlr 13 )
    : ( Vec u ) dref ( vec_new [u] )
    ( _vd_32 dref 1 ) ( bytes_extend_bytes dref ( _vd_full `url ` 0 1 ( vec_new [u] ) ) )
    : ( Vec u ) minf ( vec_new [u] )
    ( bytes_extend_bytes minf ? . t sound ( _vd_full `smhd` 0 0 ( vec_zeroed [u] 4 ) ) ( _vd_full `vmhd` 0 1 ( vec_zeroed [u] 8 ) ) )
    ( bytes_extend_bytes minf ( _vd_box `dinf` ( _vd_full `dref` 0 0 dref ) ) )
    ( bytes_extend_bytes minf ( __mf_stbl t base wide ) )
    : ( Vec u ) mdia ( _vd_full `mdhd` 1 0 mdhd )
    ( bytes_extend_bytes mdia ( _vd_full `hdlr` 0 0 hdlr ) )
    ( bytes_extend_bytes mdia ( _vd_box `minf` minf ) )
    : ( Vec u ) trak ( _vd_full `tkhd` 1 3 tkhd )
    ( bytes_extend_bytes trak ( _vd_box `edts` ( _vd_full `elst` 1 0 elst ) ) )
    ( bytes_extend_bytes trak ( _vd_box `mdia` mdia ) )
    ^ ( _vd_box `trak` trak )
}

@ __mf_moov ( Vec VidTrack ) tracks i scale i base b wide → ( Vec u ) {
    : VidTimebase film ( vid_timebase 1 scale )
    : ~ i lasts 0
    ~ t tracks {
        : i one ( vid_ts_rescale . t shown @ VidTimebase { 1 . t scale } film )
        ? > one lasts { = lasts one } {}
    }
    : ( Vec u ) mvhd ( vec_new [u] )
    ( _vd_zeros mvhd 16 ) ( _vd_32 mvhd scale ) ( bytes_push_u64_be mvhd # u64 lasts )
    ( _vd_32 mvhd 65536 ) ( _vd_16 mvhd 256 ) ( _vd_zeros mvhd 10 )
    ( _vd_matrix mvhd ) ( _vd_zeros mvhd 24 ) ( _vd_32 mvhd + 1 ( vec_len [VidTrack] tracks ) )
    : ( Vec u ) moov ( _vd_full `mvhd` 1 0 mvhd )
    : ~ i id 1
    ~ t tracks { ( bytes_extend_bytes moov ( __mf_trak t id scale base wide ) ) = id + id 1 }
    ^ ( _vd_box `moov` moov )
}

// Everything in front of the samples, of which there are `size` bytes. The
// film's own ticks are the sound's, so that its length is exact.
@ _vd_film_head ( Vec VidTrack ) tracks i size → ( Vec u ) {
    : ( Vec u ) kinds ( vec_new [u] )
    ( bytes_extend_str kinds `isom` ) ( _vd_32 kinds 512 ) ( bytes_extend_str kinds `isomiso2avc1mp41` )
    : ( Vec u ) v ( _vd_box `ftyp` kinds )
    : i scale . ( vec_at [VidTrack] tracks - ( vec_len [VidTrack] tracks ) 1 ) scale
    // (its length does not depend on the numbers in it)
    : b wide > size 4000000000
    : i base + + ( vec_len [u] v ) ( vec_len [u] ( __mf_moov tracks scale 0 wide ) ) ? wide 16 8
    ( bytes_extend_bytes v ( __mf_moov tracks scale base wide ) )
    ? wide { ( _vd_32 v 1 ) ( bytes_extend_str v `mdat` ) ( bytes_push_u64_be v # u64 + 16 size ) } { ( _vd_32 v + 8 size ) ( bytes_extend_str v `mdat` ) }
    ^ v
}
