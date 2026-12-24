// packages/video/src/mp4_track.nu — a track, from its `trak` box.
//
//   moov  mvhd                     the movie's clock and matrix
//         trak  tkhd               the track's number and matrix
//               edts elst          which part of it is shown, and when
//               mdia mdhd hdlr     its clock and what it holds
//                    minf stbl …   how it is coded and where its samples are
//         mvex  trex               defaults for samples in fragments

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `mp4_box.nu`
$ `mp4_entry.nu`
$ `mp4_samples.nu`

// More edits than this are refused: each may show the whole track once
// more, so their number bounds how much longer the video is than its file.
: i MP4_MAX_EDITS 256

// More sample descriptions than this are not looked at.
: i MP4_MAX_SETUPS 256

// A stretch of the track that is shown: the media from `media` on and
// before `end`, in the track's ticks, from `shown` on.
: Mp4Edit {
    i media
    i end
    i shown
    b rest  // nothing of the track comes after it: it never stops early
    i held  // the one picture at `media` stays for so long; 0: it plays
    i key  // when the sample at `start` is shown, in the media's time
    VidPlace start  // decoding begins here
}

// What a fragment's samples are when it does not say.
: Mp4Defaults { i dur i size i flags i setup }  // `setup` counted from 1

: Mp4Track {
    VidStream info
    ( Vec VidStream ) more  // as its further sample descriptions have it
    i id
    Mp4Tables t
    i after  // where fragments begin, 0 for a file without them
    Mp4Defaults dflt
    ( Vec Mp4Edit ) edits  // at least one
}

: Mp4Movie { i scale Mp4Matrix up }

// mvhd, whose fields after three times lie further on with 64-bit times.
@ _mp4_movie inout VidPager p %VidSource src Mp4Box moov → Mp4Movie {
    : Mp4Box h ( _mp4_find p src . moov body . moov end ( _vd_fourcc `mvhd` ) )
    ? < - . h end . h body 100 { ^ @ Mp4Movie { 1000 ( _mp4_straight ) } } {}
    : b wide == 1 ( vid_pager_u8 p src . h body )
    : i scale ( vid_pager_u32be p src + . h body ? wide 20 12 )
    ^ @ Mp4Movie { ? < scale 1 1 scale ( _mp4_matrix p src + . h body ? wide 48 36 ) }
}

// A table box: `skip` bytes in is the count, right after it the entries.
@ __mt_table inout VidPager p %VidSource src Mp4Box in s name i skip i width → Mp4Table {
    : Mp4Box b ( _mp4_find p src . in body . in end ( _vd_fourcc name ) )
    ? == . b name 0 { ^ ( _mp4_no_table ) } {}
    : i at + . b body skip
    ^ ( _mp4_table + at 4 ( vid_pager_u32be p src at ) width . b end )
}

@ __mt_tables inout VidPager p %VidSource src Mp4Box stbl → Mp4Tables {
    : ~ Mp4Tables t ( _mp4_no_tables )
    = . t stts ( __mt_table p src stbl `stts` 4 8 )
    = . t ctts ( __mt_table p src stbl `ctts` 4 8 )
    = . t stsc ( __mt_table p src stbl `stsc` 4 12 )
    = . t stco ( __mt_table p src stbl `stco` 4 4 )
    ? == 0 . . t stco off { = . t stco ( __mt_table p src stbl `co64` 4 8 ) } {}
    = . t stss ( __mt_table p src stbl `stss` 4 4 )
    = . t all_key == 0 . . t stss off
    : Mp4Box z ( _mp4_find p src . stbl body . stbl end ( _vd_fourcc `stsz` ) )
    ? != . z name 0 {
        = . t same ( vid_pager_u32be p src + . z body 4 )
        ? == . t same 0 { = . t stsz ( _mp4_table + . z body 12 ( vid_pager_u32be p src + . z body 8 ) 4 . z end ) } {
            // No table to say how many there really are, but they all have
            // to fit in the file.
            : i said ( vid_pager_u32be p src + . z body 8 )
            : i room / ( vid_source_size src ) . t same
            = . t count ? > said room room said
        }
    } {
        // stz2: sizes of 4, 8 or 16 bits
        : Mp4Box y ( _mp4_find p src . stbl body . stbl end ( _vd_fourcc `stz2` ) )
        ? != . y name 0 {
            : i bits ( vid_pager_u8 p src + . y body 7 )
            : i said ( vid_pager_u32be p src + . y body 8 )
            ? | == bits 4 | == bits 8 == bits 16 {
                = . t size_bits bits
                // counted in half bytes, which every size is made of
                : Mp4Table half ( _mp4_table + . y body 12 / + * said bits 7 8 1 . y end )
                : i room / * . half count 8 bits
                = . t stsz @ Mp4Table { . half off ? > said room room said 1 }
            } {}
        } {}
    }
    ? == . t same 0 { = . t count . . t stsz count } {}
    ^ t
}

// Sound in plain samples has a table entry a sample. They go out by the
// thousand, and their size is what the format says, whatever stsz claims.
@ __mt_plain_sound inout VidPager p %VidSource src VidStream f inout Mp4Tables t → v {
    : s c ( string_data . f codec )
    ? & == 0 ( nurl_str_eq c `pcm` ) == 0 ( nurl_str_eq c `pcm_float` ) { ^ } {}
    ? | == . t same 0 | != . . t stts count 1 != 1 ( _mp4_entry p src . t stts 0 4 ) { ^ } {}
    : i one * / . f bits 8 . f channels
    ? | < one 1 > one 1048576 { ^ } {}
    = . t same one
    : i room / ( vid_source_size src ) one
    ? > . t count room { = . t count room } {}
    = . t group 1024
}

// The most a ctts entry shows a sample before its decoding time, 0 when none
// does.
@ __mt_early inout VidPager p %VidSource src Mp4Table ctts → i {
    : ~ i least 0
    : ~ i k 0
    ~ < k . ctts count {
        : i v ( _vd_sign32 ( _mp4_entry p src ctts k 4 ) )
        ? < v least { = least v } {}
        = k + k 1
    }
    ^ - 0 least
}

// Whether the runs of stsc name later and later chunks, from the first on.
@ __mt_in_order inout VidPager p %VidSource src Mp4Table stsc → b {
    : ~ i last 0
    : ~ i k 0
    ~ < k . stsc count {
        : i first ( _mp4_entry p src stsc k 0 )
        ? <= first last { ^ F } {}
        = last first
        = k + k 1
    }
    ^ > k 0
}

// The edit list: which stretches of the track are shown, in the movie's
// ticks except where the media is meant. `start` and `key` are filled in
// once the samples can be read (mp4.nu).
@ __mt_edits inout VidPager p %VidSource src Mp4Box trak i movie_scale i scale i media_len → !( Vec Mp4Edit ) VideoErr {
    : ( Vec Mp4Edit ) edits ( vec_new [Mp4Edit] )
    : Mp4Box edts ( _mp4_find p src . trak body . trak end ( _vd_fourcc `edts` ) )
    : Mp4Box b ( _mp4_find p src . edts body . edts end ( _vd_fourcc `elst` ) )
    : b wide == 1 ( vid_pager_u8 p src . b body )
    : ~ Mp4Table t ( _mp4_no_table )
    ? & != . edts name 0 != . b name 0 {
        = t ( _mp4_table + . b body 8 ( vid_pager_u32be p src + . b body 4 ) ? wide 20 12 . b end )
    } {}
    ? > . t count MP4_MAX_EDITS { ^ @ !( Vec Mp4Edit ) VideoErr { F ( vid_err_limit `the video is put together from more than 256 pieces (edit list)` ) } } {}
    : ~ i shown 0
    : ~ i k 0
    ~ < k . t count {
        : i e + . t off * k . t width
        : i len ? wide ( vid_pager_u64be p src e ) ( vid_pager_u32be p src e )
        : i media ? wide ( vid_pager_u64be p src + e 8 ) ( _vd_sign32 ( vid_pager_u32be p src + e 4 ) )
        : i ticks ( vid_ts_scale len scale movie_scale )
        ? | | < len 0 > ticks MP4_FAR | < media -1 > media MP4_FAR { ^ @ !( Vec Mp4Edit ) VideoErr { F ( vid_err_damaged `the edit list is not one` ) } } {}
        // -1 shows nothing for a while. A length of 0 is "to the end", which
        // only the last can be.
        ? >= media 0 {
            : b rest & == len 0 == + k 1 . t count
            : i speed ( vid_pager_u32be p src + e ? wide 16 8 )
            ? & != speed 65536 != speed 0 { ^ @ !( Vec Mp4Edit ) VideoErr { F ( vid_err_unsupported `a video that is to play faster or slower than it was made (edit list)` ) } } {}
            ? & == speed 0 > ticks 0 { ( vec_push [Mp4Edit] edits @ Mp4Edit { media + media 1 shown F ticks VID_TS_NONE ( vid_place_zero ) } ) } {}
            ? & != speed 0 | rest > ticks 0 {
                : i end ? rest MP4_FAR + media ticks
                : b whole | rest & > media_len 0 >= end media_len
                ( vec_push [Mp4Edit] edits @ Mp4Edit { media end shown whole 0 VID_TS_NONE ( vid_place_zero ) } )
            } {}
        } {}
        = shown + shown ticks
        ? > shown MP4_FAR { ^ @ !( Vec Mp4Edit ) VideoErr { F ( vid_err_damaged `the edit list is not one` ) } } {}
        = k + k 1
    }
    // No list: all of it, at its own times. One that shows nothing of the
    // track: nothing of it.
    ? == 0 ( vec_len [Mp4Edit] edits ) {
        ( vec_push [Mp4Edit] edits ? == . t count 0
        @ Mp4Edit { MP4_WHOLE MP4_FAR 0 T 0 VID_TS_NONE ( vid_place_zero ) }
        @ Mp4Edit { 0 0 0 F 0 VID_TS_NONE ( vid_place_zero ) } )
    } {}
    ^ @ !( Vec Mp4Edit ) VideoErr { T edits }
}

@ __mt_kind i handler → VidStreamKind {
    ? == handler ( _vd_fourcc `vide` ) { ^ @ VidStreamKind { VidIsVideo } } {}
    ? == handler ( _vd_fourcc `soun` ) { ^ @ VidStreamKind { VidIsAudio } } {}
    ^ @ VidStreamKind { VidIsOther }
}

// How the track is coded, by its sample descriptions: the first into `f`,
// the others, where a file was put together from parts, on their own.
@ __mt_descriptions inout VidPager p %VidSource src Mp4Box stsd inout VidStream f → !( Vec VidStream ) VideoErr {
    : ( Vec VidStream ) more ( vec_new [VidStream] )
    \ ( _mp4_entry_into p src + . stsd body 8 . stsd end f )
    : ~ i at . ( _mp4_box p src + . stsd body 8 . stsd end ) end
    ~ & < at . stsd end < + 1 ( vec_len [VidStream] more ) MP4_MAX_SETUPS {
        : Mp4Box b ( _mp4_box p src at . stsd end )
        ? == . b name 0 { ^ @ !( Vec VidStream ) VideoErr { T more } } {}
        : ~ VidStream one ( vid_stream_new . f kind . f tb )
        // (what is wrong with it matters if a sample names it)
        ?? ( _mp4_entry_into p src at . stsd end one ) { T _ → {} F _ → {} }
        ( vec_push [VidStream] more one )
        = at . b end
    }
    ^ @ !( Vec VidStream ) VideoErr { T more }
}

// F for a track without the boxes a track must have.
@ _mp4_trak inout VidPager p %VidSource src Mp4Box trak Mp4Movie movie → !?Mp4Track VideoErr {
    : Mp4Box tkhd ( _mp4_find p src . trak body . trak end ( _vd_fourcc `tkhd` ) )
    : Mp4Box mdia ( _mp4_find p src . trak body . trak end ( _vd_fourcc `mdia` ) )
    : Mp4Box mdhd ( _mp4_find p src . mdia body . mdia end ( _vd_fourcc `mdhd` ) )
    : Mp4Box hdlr ( _mp4_find p src . mdia body . mdia end ( _vd_fourcc `hdlr` ) )
    : Mp4Box minf ( _mp4_find p src . mdia body . mdia end ( _vd_fourcc `minf` ) )
    : Mp4Box stbl ( _mp4_find p src . minf body . minf end ( _vd_fourcc `stbl` ) )
    : Mp4Box stsd ( _mp4_find p src . stbl body . stbl end ( _vd_fourcc `stsd` ) )
    ? | | == 0 . tkhd name | == 0 . mdia name == 0 . mdhd name | | == 0 . hdlr name == 0 . minf name | == 0 . stbl name == 0 . stsd name {
        ^ @ !?Mp4Track VideoErr { T @ ?Mp4Track { F } }
    } {}
    : b wide_t == 1 ( vid_pager_u8 p src . tkhd body )
    : b wide_m == 1 ( vid_pager_u8 p src . mdhd body )
    : i said ( vid_pager_u32be p src + . mdhd body ? wide_m 20 12 )
    : i scale ? | < said 1 > said 2147483647 1 said
    // all ones when the length is not known
    : ~ i len ? wide_m ( vid_pager_u64be p src + . mdhd body 24 ) ( vid_pager_u32be p src + . mdhd body 16 )
    ? | | < len 0 > len MP4_FAR & ! wide_m == len 4294967295 { = len 0 } {}
    : ~ VidStream f ( vid_stream_new ( __mt_kind ( vid_pager_u32be p src + . hdlr body 8 ) ) ( vid_timebase 1 scale ) )
    : ( Vec VidStream ) more \ ( __mt_descriptions p src stsd f )
    ? == . f rate 0 { ?? . f kind { VidIsAudio → { = . f rate scale } _ → {} } } {}
    ( _mp4_upright ( _mp4_then ( _mp4_matrix p src + . tkhd body ? wide_t 52 40 ) . movie up ) f )
    : ~ Mp4Tables t ( __mt_tables p src stbl )
    = . t setups + 1 ( vec_len [VidStream] more )
    ( __mt_plain_sound p src f t )
    = . f packets ? > . t group 1 0 . t count
    = . t early ( __mt_early p src . t ctts )
    = . t in_order ( __mt_in_order p src . t stsc )
    : ( Vec Mp4Edit ) edits \ ( __mt_edits p src trak . movie scale scale len )
    // Shown from the first edit to the end of the last.
    : Mp4Edit last ( vec_at [Mp4Edit] edits - ( vec_len [Mp4Edit] edits ) 1 )
    : i whole ? == . last media MP4_WHOLE len ? > . last held 0 + . last shown . last held ? < . last end MP4_FAR + . last shown - . last end . last media ? > len . last media + . last shown - len . last media 0
    = . f duration whole
    // several parts may leave samples out and show others twice
    ? > ( vec_len [Mp4Edit] edits ) 1 { = . f packets 0 } {}
    ^ @ !?Mp4Track VideoErr { T @ ?Mp4Track { T @ Mp4Track {
                f more ( vid_pager_u32be p src + . tkhd body ? wide_t 20 12 )
                t 0 @ Mp4Defaults { 0 0 0 1 } edits
            } } }
}

// How long all fragments together are, in the movie's ticks; 0 when it does
// not say.
@ _mp4_fragments_len inout VidPager p %VidSource src Mp4Box mvex → i {
    : Mp4Box b ( _mp4_find p src . mvex body . mvex end ( _vd_fourcc `mehd` ) )
    ? == . b name 0 { ^ 0 } {}
    : i n ? == 1 ( vid_pager_u8 p src . b body ) ( vid_pager_u64be p src + . b body 4 ) ( vid_pager_u32be p src + . b body 4 )
    ^ ? | < n 0 > n MP4_FAR 0 n
}

// The fragments' defaults for the track `id`, from the movie's mvex.
@ _mp4_defaults inout VidPager p %VidSource src Mp4Box mvex i id → Mp4Defaults {
    : ~ i at . mvex body
    ~ T {
        : Mp4Box b ( _mp4_find p src at . mvex end ( _vd_fourcc `trex` ) )
        ? == . b name 0 { ^ @ Mp4Defaults { 0 0 0 1 } } {}
        ? == ( vid_pager_u32be p src + . b body 4 ) id {
            ^ @ Mp4Defaults { ( vid_pager_u32be p src + . b body 12 ) ( vid_pager_u32be p src + . b body 16 ) ( vid_pager_u32be p src + . b body 20 ) ( vid_pager_u32be p src + . b body 8 ) }
        } {}
        = at . b end
    }
    ^ @ Mp4Defaults { 0 0 0 1 }
}
