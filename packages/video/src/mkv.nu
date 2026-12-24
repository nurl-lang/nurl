// packages/video/src/mkv.nu — Matroska and WebM files (RFC 9559).
//
//   Segment  SeekHead   where the other parts are
//            Info       the length of a tick, and of the whole
//            Tracks     (mkv_track.nu)
//            Cluster …  the frames (mkv_block.nu)
//            Cues       where the key frames are
//
// A frame has the time it is shown and no other: its place in the file is
// its decoding order.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `sparse.nu`
$ `demux.nu`
$ `ebml.nu`
$ `mkv_track.nu`
$ `mkv_block.nu`

// More tracks than this are not looked at.
: i MKV_MAX_TRACKS 100

: i __EBML 440786851  // 1A45DFA3
: i __SEGMENT 408125543  // 18538067
: i __SEEKHEAD 290298740  // 114D9B74
: i __INFO 357149030  // 1549A966
: i __TRACKS 374648427  // 1654AE6B
: i __CUES 475249515  // 1C53BB6B

// What a track's walk keeps in memory: a page of the file and the block it
// is in.
: MkvWindow { VidPager page MkvBlock block }

: VidMkvFile {
    % VidSource src
    i from  // what is inside the segment
    i end
    ( Vec MkvTrack ) tracks
    ( Vec MkvAt ) at
    ( Vec ? MkvWindow ) windows
    i cues  // where the Cues are, 0 for nowhere or once they are read
    ( Vec ( VidSparse VidPlace ) ) index  // by track, once they are read
}

// Whether a file that begins with `head`, 4 bytes or more, is EBML.
@ vid_is_mkv ( Slice u ) head → b { ^ == ( _vd_be32 head 0 ) __EBML }

@ __mk_no s m → !VidMkvFile VideoErr { ^ @ !VidMkvFile VideoErr { F ( vid_err_damaged m ) } }

// Where the parts of a segment are; 0 for one not found.
: MkvParts { i info i tracks i cues i clusters }

@ __mk_note inout MkvParts w i id i at → v {
    ? & == id __INFO == . w info 0 { = . w info at } {}
    ? & == id __TRACKS == . w tracks 0 { = . w tracks at } {}
    ? & == id __CUES == . w cues 0 { = . w cues at } {}
}

// What a SeekHead names. Its places count from the segment's inside, and
// what is there is looked at before it is believed.
@ __mk_seekhead inout VidPager p %VidSource src EbmlItem head i from i end inout MkvParts w → v {
    : ~ EbmlItem x ( _eb_item p src . head body . head end )
    ~ != . x id 0 {
        ? == . x id 19899 {  // 4DBB Seek
            : ~ i id 0
            : ~ i off -1
            : ~ EbmlItem y ( _eb_item p src . x body . x end )
            ~ != . y id 0 {
                ? == . y id 21419 { = id ( _eb_uint p src y ) } {}  // 53AB
                ? == . y id 21420 { = off ( _eb_uint p src y ) } {}  // 53AC
                = y ( _eb_item p src . y end . x end )
            }
            ? & >= off 0 < off - end from {
                ? == id . ( _eb_item p src + from off end ) id { ( __mk_note w id + from off ) } {}
            } {}
        } {}
        = x ( _eb_item p src . x end . head end )
    }
}

// Read what describes the file: up to the first cluster, and what the
// SeekHead says comes after.
@ vid_mkv_parse sink %VidSource src → !VidMkvFile VideoErr {
    : i size ( vid_source_size src )
    : ~ VidPager p ( vid_pager_new )
    : EbmlItem head ( _eb_item p src 0 size )
    ? != . head id __EBML { ^ ( __mk_no `not a Matroska file (no EBML header)` ) } {}
    : ~ EbmlItem seg ( _eb_item p src . head end size )
    ~ & != . seg id 0 != . seg id __SEGMENT { = seg ( _eb_item p src . seg end size ) }
    ? == . seg id 0 { ^ ( __mk_no `the Matroska file has no segment` ) } {}
    : i from . seg body
    : i end . seg end
    : ~ MkvParts w @ MkvParts { 0 0 0 0 }
    : ~ EbmlItem heads ( _eb_item p src end end )
    : ~ EbmlItem x ( _eb_item p src from end )
    ~ & != . x id 0 == . w clusters 0 {
        ? == . x id 524531317 { = . w clusters . x at } {
            ? & == . x id __SEEKHEAD == . heads id 0 { = heads x } {}
            ( __mk_note w . x id . x at )
            = x ( _eb_item p src . x end end )
        }
    }
    ? != . heads id 0 { ( __mk_seekhead p src heads from end w ) } {}
    ? == . w tracks 0 { ^ ( __mk_no `the Matroska file has no tracks` ) } {}
    // Info: the length of a tick in ns, and the length of the whole in ticks.
    : ~ i scale 1000000
    : ~ i length 0
    ? != . w info 0 {
        : EbmlItem info ( _eb_item p src . w info end )
        = x ( _eb_item p src . info body . info end )
        ~ != . x id 0 {
            ? == . x id 2807729 { = scale ( _eb_uint p src x ) } {}  // 2AD7B1
            ? == . x id 17545 { = length ( _eb_float p src x ) } {}  // 4489
            = x ( _eb_item p src . x end . info end )
        }
    } {}
    ? | < scale 1 > scale 2147483647 { ^ ( __mk_no `the Matroska file's clock is not one` ) } {}
    : EbmlItem list ( _eb_item p src . w tracks end )
    : ( Vec MkvTrack ) tracks ( vec_new [MkvTrack] )
    = x ( _eb_item p src . list body . list end )
    ~ & != . x id 0 < ( vec_len [MkvTrack] tracks ) MKV_MAX_TRACKS {
        ? == . x id 174 { ( vec_push [MkvTrack] tracks \ ( _mkv_track p src x scale ) ) } {}  // AE
        = x ( _eb_item p src . x end . list end )
    }
    ? . p failed { ^ @ !VidMkvFile VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
    ? == 0 ( vec_len [MkvTrack] tracks ) { ^ ( __mk_no `the Matroska file has no tracks` ) } {}
    : MkvAt first ( _mkv_from ? == . w clusters 0 end . w clusters )
    : ( Vec MkvTrack ) ready ( vec_new [MkvTrack] )
    : ( Vec MkvAt ) at ( vec_new [MkvAt] )
    : ( Vec ? MkvWindow ) windows ( vec_new [? MkvWindow] )
    ~ t tracks {
        : ~ MkvWindow win ( __mk_window )
        : i start ( __mk_start src end t win first )
        : ~ VidStream info . t info
        = . info start start
        = . info duration ? & > length 0 > length start - length start 0
        ( vec_push [MkvTrack] ready @ MkvTrack { info . t number . t each . t delay . t prefix } )
        ( vec_push [MkvAt] at first )
        ( vec_push [? MkvWindow] windows @ ?MkvWindow { T win } )
    }
    ^ @ !VidMkvFile VideoErr { T @ VidMkvFile { src from end ready at windows . w cues ( vec_new [( VidSparse VidPlace )] ) } }
}

@ __mk_window → MkvWindow { ^ @ MkvWindow { ( vid_pager_new ) ( _mkv_no_block ) } }

// When the track's first frame is shown. No format here stores a picture
// more than 16 places late.
@ __mk_start %VidSource src i end MkvTrack t inout MkvWindow w MkvAt from → i {
    : ~ MkvAt c from
    : ~ i start VID_TS_NONE
    : ~ i seen 0
    ~ < seen 17 {
        // An error here is met again, and told, by whoever reads the packets.
        : ?VidPacket got ?? ( _mkv_frame . w page src end 0 t . w block c ) { T x → x F _ → @ ?VidPacket { F } }
        ?? got {
            F → { = seen 17 }
            T p → {
                = seen + seen 1
                ? & != . p pts VID_TS_NONE | == start VID_TS_NONE < . p pts start { = start . p pts } {}
            }
        }
    }
    ^ ? == start VID_TS_NONE 0 start
}

// Read the Cues, once: places of key frames by track, as many as the
// sparse lists keep.
@ __mk_cues inout VidMkvFile f → v {
    : ~ VidPager p ( vid_pager_new )
    : i n ( vec_len [MkvTrack] . f tracks )
    : ~ ( Vec ( VidSparse VidPlace ) ) index ( vec_new [( VidSparse VidPlace )] )
    : ~ i k 0
    ~ < k n { ( vec_push [( VidSparse VidPlace )] index ( vid_sparse_new [VidPlace] ) ) = k + k 1 }
    : EbmlItem all ( _eb_item p . f src . f cues . f end )
    = . f cues 0
    : ~ EbmlItem x ( _eb_item p . f src . all body . all end )
    ~ != . x id 0 {
        ? == . x id 187 {  // BB CuePoint
            : ~ i time -1
            : ~ EbmlItem y ( _eb_item p . f src . x body . x end )
            ~ != . y id 0 {
                ? == . y id 179 { = time ( _eb_uint p . f src y ) } {}  // B3
                ? & == . y id 183 >= time 0 {  // B7 CueTrackPositions
                    : ~ i track 0
                    : ~ i cluster -1
                    : ~ i inside -1
                    : ~ EbmlItem z ( _eb_item p . f src . y body . y end )
                    ~ != . z id 0 {
                        ? == . z id 247 { = track ( _eb_uint p . f src z ) } {}  // F7
                        ? == . z id 241 { = cluster ( _eb_uint p . f src z ) } {}  // F1
                        ? == . z id 240 { = inside ( _eb_uint p . f src z ) } {}  // F0
                        = z ( _eb_item p . f src . z end . y end )
                    }
                    ? & >= cluster 0 < cluster - . f end . f from {
                        : ~ MkvAt c ( _mkv_from + . f from cluster )
                        ? & >= inside 0 < inside - . f end . f from { = . c skip + inside 1 } {}
                        = k 0
                        ~ < k n {
                            ? == track . ( vec_at [MkvTrack] . f tracks k ) number {
                                : i pts - time . ( vec_at [MkvTrack] . f tracks k ) delay
                                ( vec_update [( VidSparse VidPlace )] index k \ inout ( VidSparse VidPlace ) l → v { ( vid_sparse_note [VidPlace] l pts ( _mkv_place c ) ) } )
                            } {}
                            = k + k 1
                        }
                    } {}
                } {}
                = y ( _eb_item p . f src . y end . x end )
            }
        } {}
        = x ( _eb_item p . f src . x end . all end )
    }
    = . f index index
}

% VidDemuxer VidMkvFile {
    @ vid_demux_name VidMkvFile self → s { ^ `matroska` }
    @ vid_demux_streams VidMkvFile self → i { ^ ( vec_len [MkvTrack] . self tracks ) }
    @ vid_demux_info VidMkvFile self i k → VidStream { ^ . ( vec_at [MkvTrack] . self tracks k ) info }
    @ vid_demux_setup VidMkvFile self i k i n → VidStream { ^ . ( vec_at [MkvTrack] . self tracks k ) info }
    @ vid_demux_next inout VidMkvFile self i k → !?VidPacket VideoErr {
        : ~ MkvWindow w ( __mk_take self k )
        : ~ MkvAt c ( vec_at [MkvAt] . self at k )
        : !?VidPacket VideoErr r ( _mkv_frame . w page . self src . self end k ( vec_at [MkvTrack] . self tracks k ) . w block c )
        // after a failed read the packet is still to come, from a new page
        ? ! . . w page failed {
            ( vec_put [MkvAt] . self at k c )
            ( vec_put [? MkvWindow] . self windows k @ ?MkvWindow { T w } )
        } {}
        ^ r
    }
    @ vid_demux_tell VidMkvFile self i k → VidPlace { ^ ( _mkv_place ( vec_at [MkvAt] . self at k ) ) }
    @ vid_demux_go inout VidMkvFile self i k VidPlace p → v { ( vec_put [MkvAt] . self at k ( _mkv_at p ) ) }
    @ vid_demux_index inout VidMkvFile self i k i pts → ?VidPlace {
        ? != . self cues 0 { ( __mk_cues self ) } {}
        ? == 0 ( vec_len [( VidSparse VidPlace )] . self index ) { ^ @ ?VidPlace { F } } {}
        ^ ( vid_sparse_find [VidPlace] ( vec_at [( VidSparse VidPlace )] . self index k ) pts )
    }
    @ vid_demux_read inout VidMkvFile self VidPacket p → !( Vec u ) VideoErr {
        : ( Vec u ) prefix . ( vec_at [MkvTrack] . self tracks . p stream ) prefix
        : i n ( vec_len [u] prefix )
        ? == n 0 { ^ ( vid_source_take . self src . p off . p size ) } {}
        : ( Vec u ) rest \ ( vid_source_take . self src . p off - . p size n )
        : ( Vec u ) out ( vec_clone [u] prefix )
        ( vec_extend [u] out rest )
        ^ @ !( Vec u ) VideoErr { T out }
    }
}

// Take track k's window out of the file, so that both can be changed.
@ __mk_take inout VidMkvFile f i k → MkvWindow {
    ?? ( vec_replace [? MkvWindow] . f windows k @ ?MkvWindow { F } ) {
        T had → { ?? had { T w → { ^ w } F → {} } }
        F → {}
    }
    ^ ( __mk_window )
}
