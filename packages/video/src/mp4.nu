// packages/video/src/mp4.nu — MP4 and QuickTime (MOV) files.
//
// The movie's header says where every sample is (mp4_samples.nu); in a
// fragmented file the header is short and each fragment says it for its own
// (mp4_frag.nu). On both lies the edit list: which stretch of the track is
// shown, and from when. A stretch rarely begins at a key sample, so decoding
// begins at the one before it, with packets marked hidden.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/option.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `mp4_box.nu`
$ `mp4_entry.nu`
$ `mp4_samples.nu`
$ `mp4_track.nu`
$ `mp4_frag.nu`
$ `mp4_index.nu`

// More tracks than this are not looked at.
: i MP4_MAX_TRACKS 100

// Where a track's walk stands. As a Place: Mp4At's fields a to k; in
// fragments n and dts and Mp4FragAt's; m is the edit, doubled, plus one in
// fragments.
: Mp4Cursor { Mp4At at Mp4FragAt frag b fragged i edit }

// What a track's walk keeps in memory: a page of every table, the run it is
// in, and how far seeks have gone through the tables.
: Mp4Window { Mp4Pages g VidPager page Mp4Run run Mp4Runs runs }

: VidMp4File {
    % VidSource src
    ( Vec Mp4Track ) tracks
    ( Vec Mp4Cursor ) at
    ( Vec ? Mp4Window ) windows
}

@ __mp_place Mp4Cursor c → VidPlace {
    : Mp4At a . c at
    ? . c fragged {
        : Mp4FragAt f . c frag
        ^ @ VidPlace { . a n . a dts . f moof . f run . f k . f off 0 0 0 0 0 + * . c edit 2 1 }
    } {}
    ^ @ VidPlace { . a n . a dts . a stts_i . a stts_left . a ctts_i . a ctts_left . a stsc_i . a chunk . a chunk_left . a off . a key_i * . c edit 2 }
}

@ __mp_cursor VidPlace p → Mp4Cursor {
    : i edit >> . p m 1
    ? != 0 & . p m 1 {
        : ~ Mp4At a ( _mp4_first )
        = . a n . p a
        = . a dts . p b
        ^ @ Mp4Cursor { a @ Mp4FragAt { . p c . p d . p e . p f } T edit }
    } {}
    ^ @ Mp4Cursor { @ Mp4At { . p a . p b . p c . p d . p e . p f . p g . p h . p j . p k . p l } @ Mp4FragAt { 0 0 0 0 } F edit }
}

// The track's next sample as it is stored: from the movie's tables, then
// from the fragments.
@ __mp_sample %VidSource src Mp4Track t inout Mp4Window w inout Mp4Cursor c → !?Mp4Sample VideoErr {
    ? ! . c fragged {
        : ?Mp4Sample got \ ( _mp4_sample . w g src . t t . c at )
        ? | ( opt_is_some [Mp4Sample] got ) == 0 . t after { ^ @ !?Mp4Sample VideoErr { T got } } {}
        = . c fragged T
        = . c frag @ Mp4FragAt { . t after 0 0 0 }
    } {}
    : ~ i dts . . c at dts
    : ?Mp4Sample got \ ( _mp4_frag_sample . w page src . t id . t dflt . . t t setups . w run . c frag dts )
    = . . c at dts dts
    ? ( opt_is_some [Mp4Sample] got ) { = . . c at n + . . c at n 1 } {
        // (a fragment that cannot be read is not the end)
        ? . . w page failed { ^ @ !?Mp4Sample VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
    }
    ^ @ !?Mp4Sample VideoErr { T got }
}

@ __mp_window → Mp4Window { ^ @ Mp4Window { ( _mp4_pages ) ( vid_pager_new ) ( _mp4_no_run ) ( _mp4_runs ) } }

// Take track k's window out of the file, so that both can be changed.
@ __mp_take inout VidMp4File f i k → Mp4Window {
    ?? ( vec_replace [? Mp4Window] . f windows k @ ?Mp4Window { F } ) {
        T had → { ?? had { T w → { ^ w } F → {} } }
        F → {}
    }
    ^ ( __mp_window )
}

// Back it goes, and the track's cursor with it, unless a read failed: then
// the packet is still to come, and is read from new pages.
@ __mp_give inout VidMp4File f i k sink Mp4Window w Mp4Cursor c → v {
    ? | . . w page failed ( _mp4_pages_failed . w g ) { ^ } {}
    ( vec_put [Mp4Cursor] . f at k c )
    ( vec_put [? Mp4Window] . f windows k @ ?Mp4Window { T w } )
}

// ── Edits ───────────────────────────────────────────────────────────

// The edits with where each one's decoding begins: the last key sample shown
// at or before its first moment, or for sound, which is made out of what was
// before too, a second earlier. One walk serves all edits, in the order of
// their media times, and ends where the last one begins.
@ __mp_starts %VidSource src Mp4Track t inout Mp4Window w → ( Vec Mp4Edit ) {
    : ( Vec Mp4Edit ) edits ( vec_clone [Mp4Edit] . t edits )
    : i n ( vec_len [Mp4Edit] edits )
    : i before ?? . . t info kind { VidIsAudio → . . . t info tb den _ → 0 }
    // the edits' numbers by media time: a list this short may be sorted by
    // insertion
    : ( Vec i ) order ( vec_new [i] )
    : ~ i e 0
    ~ < e n {
        : ~ i at ( vec_len [i] order )
        ( vec_push [i] order e )
        ~ & > at 0 > . ( vec_at [Mp4Edit] edits ( vec_at [i] order - at 1 ) ) media . ( vec_at [Mp4Edit] edits e ) media {
            ( vec_put [i] order at ( vec_at [i] order - at 1 ) )
            = at - at 1
        }
        ( vec_put [i] order at e )
        = e + e 1
    }
    : ~ Mp4Cursor c @ Mp4Cursor { ( _mp4_first ) @ Mp4FragAt { 0 0 0 0 } F 0 }
    : ~ VidPlace best ( __mp_place c )
    : ~ i key VID_TS_NONE
    : ~ i j 0
    ~ < j n {
        : VidPlace here ( __mp_place c )
        // An unreadable table ends the walk; whoever reads that far hears why.
        : ?Mp4Sample got ?? ( __mp_sample src t w c ) { T x → x F _ → @ ?Mp4Sample { F } }
        : ~ i upto 9223372036854775807  // edits before this time have their start
        ?? got {
            F → {}
            T s → {
                = upto VID_TS_NONE
                ? . s key { = upto . s cts } {}
                ? & != . s dts VID_TS_NONE > . s dts upto { = upto . s dts } {}
            }
        }
        ~ & < j n < - . ( vec_at [Mp4Edit] edits ( vec_at [i] order j ) ) media before upto {
            : i which ( vec_at [i] order j )
            : ~ Mp4Edit one ( vec_at [Mp4Edit] edits which )
            = . one start best
            = . . one start m | << which 1 & . best m 1
            = . one key key
            ( vec_put [Mp4Edit] edits which one )
            = j + j 1
        }
        ?? got {
            T s → { ? . s key { = best here = key . s cts } {} }
            F → {}
        }
    }
    ^ edits
}

// Is an edit over at the sample before `c`, which is decoded at its `end` or
// after? A picture may be shown earlier than it is decoded, so the next ones are
// asked. (None is stored more than 16 places late.)
@ __mp_over %VidSource src Mp4Track t i end inout Mp4Window w Mp4Cursor c → !b VideoErr {
    : ~ Mp4Cursor ahead c
    : ~ i k 0
    ~ < k 16 {
        ?? ( __mp_sample src t w ahead ) {
            F e → {
                // A failed read is tried again; what is damaged behind the end
                // is no matter.
                ? | . . w page failed ( _mp4_pages_failed . w g ) { ^ @ !b VideoErr { F e } } {}
                = k 16
            }
            T got → { ?? got { T s → { ? < . s cts end { ^ @ !b VideoErr { T F } } {} } F → { = k 16 } } }
        }
        = k + k 1
    }
    ^ @ !b VideoErr { T T }
}

// The track's next packet, which is of stream k: the edits one after the other, each from its
// key sample to its end.
@ __mp_packet %VidSource src Mp4Track t i k inout Mp4Window w inout Mp4Cursor c → !?VidPacket VideoErr {
    : i edits ( vec_len [Mp4Edit] . t edits )
    : b sound ?? . . t info kind { VidIsAudio → T _ → F }
    ~ < . c edit edits {
        : Mp4Edit e ( vec_at [Mp4Edit] . t edits . c edit )
        // a list that shows nothing of the track
        ? == . e media . e end { = . c edit edits continue } {}
        : b first == . . c at n . . e start a
        : ?Mp4Sample got \ ( __mp_sample src t w c )
        : ~ b over F
        ?? got {
            F → { = over T }
            T s → {
                ? && && && && ! . e rest != . s dts VID_TS_NONE >= . s dts . e end >= . s cts . e end \ ( __mp_over src t . e end w c ) { = over T } {
                    ? == . e media MP4_WHOLE {
                        ^ ( vid_some_packet @ VidPacket { k . s off . s size . s cts . s dts . s dur . s key F F . s setup } )
                    } {}
                    : i to + . e shown - . e end . e media  // when the edit is over
                    : i dts ? == . s dts VID_TS_NONE VID_TS_NONE + . e shown - . s dts . e media
                    ? >= . s cts . e end {
                        // Later than the edit, but stored before the last of
                        // it. Nobody should begin decoding here.
                        ^ ( vid_some_packet @ VidPacket { k . s off . s size to ? > dts to to dts . s dur F T & first > . c edit 0 . s setup } )
                    } {}
                    : i pts + . e shown - . s cts . e media
                    : b before <= + . s cts . s dur . e media  // it is over by then
                    ? & > . e held 0 | == . s cts . e media ! before {
                        // the picture that is held
                        ^ ( vid_some_packet @ VidPacket { k . s off . s size . e shown ? > dts . e shown . e shown dts . e held . s key F & first > . c edit 0 . s setup } )
                    } {}
                    : b early ? > . e held 0 T ? sound before < . s cts . e media
                    ? ! early {
                        ^ ( vid_some_packet @ VidPacket { k . s off . s size pts dts . s dur . s key F & first > . c edit 0 . s setup } )
                    } {}
                    // Before the edit: needed by what comes, unless it is
                    // shown before the very key sample decoding began at.
                    ? | . s key >= . s cts . e key {
                        ^ ( vid_some_packet @ VidPacket { k . s off . s size . e shown ? > dts . e shown . e shown dts . s dur . s key T & first > . c edit 0 . s setup } )
                    } {}
                }
            }
        }
        ? over {
            : i next + . c edit 1
            ? < next edits { = c ( __mp_cursor . ( vec_at [Mp4Edit] . t edits next ) start ) } { = . c edit next }
        } {}
    }
    ^ ( vid_no_packet )
}

// Before a key sample shown at or before `pts`, by the movie's tables: in
// the last edit that has begun by then. Fragments have no tables.
@ __mp_key_place %VidSource src Mp4Track t inout Mp4Window w i pts → ?VidPlace {
    : ~ i e - ( vec_len [Mp4Edit] . t edits ) 1
    ~ & > e 0 > . ( vec_at [Mp4Edit] . t edits e ) shown pts { = e - e 1 }
    : Mp4Edit edit ( vec_at [Mp4Edit] . t edits e )
    ? > . edit shown pts { ^ @ ?VidPlace { F } } {}
    : ~ i time ? == . edit media MP4_WHOLE pts + . edit media - pts . edit shown
    ? >= time . edit end { = time - . edit end 1 } {}
    ?? ( _mp4_find_key . w g src . t t . w runs time ) {
        F → { ^ @ ?VidPlace { F } }
        T c → {
            // Past the tables come the fragments, if there are any. An edit
            // begins no earlier than where it begins.
            ? & != 0 . t after >= + . c n 1 . . t t count { ^ @ ?VidPlace { F } } {}
            ? < . c n . . edit start a { ^ @ ?VidPlace { F } } {}
            ^ @ ?VidPlace { T ( __mp_place @ Mp4Cursor { c @ Mp4FragAt { 0 0 0 0 } F e } ) }
        }
    }
}

// ── Opening ─────────────────────────────────────────────────────────

// Whether a file that begins with `head`, 8 bytes or more, is an MP4 or MOV:
// by the name of its first box. The oldest ones have no ftyp.
@ vid_is_mp4 ( Slice u ) head → b {
    : i name ( _vd_be32 head 4 )
    ? | | == name ( _vd_fourcc `ftyp` ) == name ( _vd_fourcc `moov` ) == name ( _vd_fourcc `mdat` ) { ^ T } {}
    ? | | == name ( _vd_fourcc `free` ) == name ( _vd_fourcc `skip` ) == name ( _vd_fourcc `wide` ) { ^ T } {}
    ^ | == name ( _vd_fourcc `styp` ) == name ( _vd_fourcc `pnot` )
}

// Read the movie header, wherever in the file it is.
@ vid_mp4_parse sink %VidSource src → !VidMp4File VideoErr {
    : i size ( vid_source_size src )
    : ~ VidPager p ( vid_pager_new )
    : Mp4Box moov ( _mp4_find p src 0 size ( _vd_fourcc `moov` ) )
    ? . p failed { ^ @ !VidMp4File VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
    ? == . moov name 0 { ^ @ !VidMp4File VideoErr { F ( vid_err_damaged `the MP4 has no movie header (moov): it is cut short, or was never finished` ) } } {}
    ? != 0 . ( _mp4_find p src . moov body . moov end ( _vd_fourcc `cmov` ) ) name {
        ^ @ !VidMp4File VideoErr { F ( vid_err_unsupported `a compressed movie header (cmov) is not read here` ) }
    } {}
    : Mp4Movie movie ( _mp4_movie p src moov )
    : Mp4Box mvex ( _mp4_find p src . moov body . moov end ( _vd_fourcc `mvex` ) )
    : ( Vec Mp4Track ) tracks ( vec_new [Mp4Track] )
    : ~ i at . moov body
    : ~ b more T
    ~ & more < ( vec_len [Mp4Track] tracks ) MP4_MAX_TRACKS {
        : Mp4Box trak ( _mp4_find p src at . moov end ( _vd_fourcc `trak` ) )
        = at . trak end
        ? == . trak name 0 { = more F } {
            ?? \ ( _mp4_trak p src trak movie ) {
                F → {}
                T t → {
                    : ~ Mp4Track one t
                    ? != . mvex name 0 {
                        = . one after . moov end
                        = . one dflt ( _mp4_defaults p src mvex . one id )
                        // The other headers speak of what is not in fragments.
                        = . . one info packets 0
                        = . . one info duration ( vid_ts_scale ( _mp4_fragments_len p src mvex ) . . . one info tb den . movie scale )
                    } {}
                    ( vec_push [Mp4Track] tracks one )
                }
            }
        }
    }
    : i n ( vec_len [Mp4Track] tracks )
    ? == 0 n { ^ @ !VidMp4File VideoErr { F ( vid_err_damaged `the MP4 has no tracks` ) } } {}
    : ( Vec Mp4Track ) ready ( vec_new [Mp4Track] )
    : ( Vec Mp4Cursor ) cursors ( vec_new [Mp4Cursor] )
    : ( Vec ? Mp4Window ) windows ( vec_new [? Mp4Window] )
    ~ t tracks {
        : ~ Mp4Window w ( __mp_window )
        : Mp4Track one ( __mp_begin src t w > n 1 )
        ( vec_push [Mp4Cursor] cursors ( __mp_cursor . ( vec_at [Mp4Edit] . one edits 0 ) start ) )
        ( vec_push [? Mp4Window] windows @ ?Mp4Window { T w } )
        ( vec_push [Mp4Track] ready one )
    }
    ^ @ !VidMp4File VideoErr { T @ VidMp4File { src ready cursors windows } }
}

// The part of opening a track that reads samples: where its edits begin, and
// when its first packet is shown.
@ __mp_begin %VidSource src Mp4Track t inout Mp4Window w b others → Mp4Track {
    : ~ VidStream info . t info
    : Mp4Track ready @ Mp4Track { info ( mem_dup . t more ) . t id . t t . t after . t dflt ( __mp_starts src t w ) }
    : Mp4Edit first ( vec_at [Mp4Edit] . ready edits 0 )
    : ~ Mp4Cursor c ( __mp_cursor . first start )
    // No format here stores a picture more than 16 places late.
    : ~ i start VID_TS_NONE
    : ~ i seen 0
    ~ < seen 17 {
        // An error here is met again, and told, by whoever reads the packets.
        : ?VidPacket got ?? ( __mp_packet src ready 0 w c ) { T x → x F _ → @ ?VidPacket { F } }
        ?? got {
            F → { = seen 17 }
            T p → {
                ? ! . p hidden {
                    = seen + seen 1
                    ? | == start VID_TS_NONE < . p pts start { = start . p pts } {}
                } {}
            }
        }
    }
    = . info start ? == start VID_TS_NONE 0 start
    // An edit list's length counts from the presentation's beginning.
    ? & != . first media MP4_WHOLE > . info duration . info start { = . info duration - . info duration . info start } {}
    : s codec ( string_data . info codec )
    : b still | != 0 ( nurl_str_eq codec `mjpeg` ) != 0 ( nurl_str_eq codec `png` )
    = . info cover & & still others == 1 . info packets
    ^ @ Mp4Track { info ( mem_dup . t more ) . t id . t t . t after . t dflt . ready edits }
}

% VidDemuxer VidMp4File {
    @ vid_demux_name VidMp4File self → s { ^ `mp4` }
    @ vid_demux_streams VidMp4File self → i { ^ ( vec_len [Mp4Track] . self tracks ) }
    @ vid_demux_info VidMp4File self i k → VidStream { ^ . ( vec_at [Mp4Track] . self tracks k ) info }
    @ vid_demux_setup VidMp4File self i k i n → VidStream {
        : Mp4Track t ( vec_at [Mp4Track] . self tracks k )
        ? | < n 1 > n ( vec_len [VidStream] . t more ) { ^ . t info } {}
        : VidStream one ( vec_at [VidStream] . t more - n 1 )
        : VidStream f . t info
        ^ @ VidStream {
            . f kind . one codec . one tag . one setup . f tb . f start . f duration . f packets
            . one width . one height . f rotation . f mirror . one sar_num . one sar_den . one colour . f counted . f cover
            . one rate . one channels . one bits
        }
    }
    @ vid_demux_next inout VidMp4File self i k → !?VidPacket VideoErr {
        : ~ Mp4Window w ( __mp_take self k )
        : ~ Mp4Cursor c ( vec_at [Mp4Cursor] . self at k )
        : !?VidPacket VideoErr r ( __mp_packet . self src ( vec_at [Mp4Track] . self tracks k ) k w c )
        ( __mp_give self k w c )
        ^ r
    }
    @ vid_demux_tell VidMp4File self i k → VidPlace { ^ ( __mp_place ( vec_at [Mp4Cursor] . self at k ) ) }
    @ vid_demux_go inout VidMp4File self i k VidPlace p → v { ( vec_put [Mp4Cursor] . self at k ( __mp_cursor p ) ) }
    @ vid_demux_index inout VidMp4File self i k i pts → ?VidPlace {
        : ~ Mp4Window w ( __mp_take self k )
        : ?VidPlace at ( __mp_key_place . self src ( vec_at [Mp4Track] . self tracks k ) w pts )
        ( __mp_give self k w ( vec_at [Mp4Cursor] . self at k ) )
        ^ at
    }
    @ vid_demux_read inout VidMp4File self VidPacket p → !( Vec u ) VideoErr { ^ ( vid_source_take . self src . p off . p size ) }
}
