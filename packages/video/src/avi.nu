// packages/video/src/avi.nu — AVI: a RIFF tree of little-endian chunks.
//
//   RIFF 'AVI '  LIST hdrl  (LIST strl  strh strf …) for each stream
//                LIST movi  NNdc / NNdb / NNwb …      the packets
//                idx1                                 which are key packets
//   RIFF 'AVIX'  LIST movi …                          past the first gigabyte
//
// Packet n of a video stream lasts from n to n + 1 ticks of dwScale/dwRate:
// AVI has no other timestamps. A chunk of no bytes repeats the picture
// before it, so it takes its place in time and yields no packet.
//
// Packets are found by walking the movi chunks. idx1 is only asked which of
// them are keys, and only for a codec that has others.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`

// More streams than this are not looked at.
: i VID_AVI_MAX_STREAMS 100

: VidAviSpan { i off i end }

// Where a stream's walk stands: the next chunk and its time. `idx` is the
// idx1 entry to look at next. As a Place: a to d.
: VidAviCursor { i span i off i n i idx }

: VidAviStream {
    VidStream info
    i block  // sound: bytes that last one tick, 0 when whole frames do
    i align  // …and then the most bytes a frame has, 0 when not said
    b all_key  // every packet can be decoded alone
}

: VidAviFile {
    % VidSource src
    i size
    ( Vec VidAviStream ) streams
    ( Vec VidAviCursor ) at  // each stream's cursor
    ( Vec VidAviSpan ) movi  // the movi lists, one a gigabyte or so
    i idx_off  // idx1's entries, 16 bytes each
    i idx_count
    VidPager page
    VidPager idx_page
}

// Tags are compared without regard to case: MJPG and mjpg are both about.
@ __avi_fold i tag → i { ^ & tag 3755991007 }

@ __avi_named i tag s name → b { ^ == ( __avi_fold tag ) ( __avi_fold ( _vd_fourcc name ) ) }

// (Matroska has the same codes inside a bitmap header.)
@ _vd_avi_codec i tag → s {
    ? | | ( __avi_named tag `MJPG` ) ( __avi_named tag `AVRN` ) ( __avi_named tag `LJPG` ) { ^ `mjpeg` } {}
    ? | | ( __avi_named tag `H264` ) ( __avi_named tag `X264` ) ( __avi_named tag `AVC1` ) { ^ `h264` } {}
    ? | | ( __avi_named tag `HEVC` ) ( __avi_named tag `HVC1` ) ( __avi_named tag `H265` ) { ^ `hevc` } {}
    ? | | | ( __avi_named tag `XVID` ) ( __avi_named tag `DX50` ) ( __avi_named tag `DIVX` ) ( __avi_named tag `MP4V` ) { ^ `mpeg4` } {}
    ? | == tag 0 ( __avi_named tag `DIB ` ) { ^ `rawvideo` } {}
    ^ ``
}

@ __avi_sound i format → s {
    ? == format 1 { ^ `pcm` } {}
    ? == format 3 { ^ `pcm_float` } {}
    ? == format 6 { ^ `pcm_alaw` } {}
    ? == format 7 { ^ `pcm_mulaw` } {}
    ? == format 80 { ^ `mp2` } {}
    ? == format 85 { ^ `mp3` } {}
    ? | == format 255 == format 5648 { ^ `aac` } {}
    ? == format 8192 { ^ `ac3` } {}
    ^ ``
}

// strh and strf of one stream.
@ __avi_stream ( Slice u ) strh ( Slice u ) strf → VidAviStream {
    : i kind ( _vd_be32 strh 0 )
    : b video == kind ( _vd_fourcc `vids` )
    : b sound == kind ( _vd_fourcc `auds` )
    : ~ i scale ( _vd_le32 strh 20 )
    : ~ i rate ( _vd_le32 strh 24 )
    ? | < scale 1 < rate 1 { = scale 1 = rate ? sound & 1 1 25 } {}
    : ~ VidStream f ( vid_stream_new ? video @ VidStreamKind { VidIsVideo } ? sound @ VidStreamKind { VidIsAudio } @ VidStreamKind { VidIsOther } ( vid_timebase scale rate ) )
    = . f start ( _vd_le32 strh 28 )
    = . f duration ( _vd_le32 strh 32 )
    : ~ i block 0
    : ~ i align 0
    ? video {
        = . f packets ( _vd_le32 strh 32 )
        = . f width ( _vd_le32 strf 4 )
        : i h ( _vd_sign32 ( _vd_le32 strf 8 ) )
        = . f height ? < h 0 - 0 h h
        : i tag ( _vd_be32 strf 16 )
        = . f tag ( _vd_fourcc_text tag )
        = . f codec ( string_from ( _vd_avi_codec tag ) )
        ? > ( slice_len [u] strf ) 40 { = . f setup ( slice_to_vec [u] ( slice_window [u] strf 40 - ( slice_len [u] strf ) 40 ) ) } {}
    } {}
    ? sound {
        = . f tag ( string_from `format ` )
        ( string_push_int . f tag ( _vd_le16 strf 0 ) )
        = . f codec ( string_from ( __avi_sound ( _vd_le16 strf 0 ) ) )
        = . f channels ( _vd_le16 strf 2 )
        = . f rate ( _vd_le32 strf 4 )
        = . f bits ( _vd_le16 strf 14 )
        ? > ( slice_len [u] strf ) 18 { = . f setup ( slice_to_vec [u] ( slice_window [u] strf 18 - ( slice_len [u] strf ) 18 ) ) } {}
        = block ( _vd_le32 strh 44 )
        = align ( _vd_le16 strf 12 )
    } {}
    : b alone != 0 ( nurl_str_eq ( string_data . f codec ) `mjpeg` )
    = . f counted & video ! alone
    ^ @ VidAviStream { f block align | ! video alone }
}

// Whether a file that begins with `head`, 12 bytes or more, is an AVI.
@ vid_is_avi ( Slice u ) head → b { ^ & == ( _vd_be32 head 0 ) ( _vd_fourcc `RIFF` ) == ( _vd_be32 head 8 ) ( _vd_fourcc `AVI ` ) }

@ __avi_no s m → !VidAviFile VideoErr { ^ @ !VidAviFile VideoErr { F ( vid_err_damaged m ) } }

// Read the headers and note where the packets are. Every other chunk of the
// file is stepped over by its size.
@ vid_avi_parse sink %VidSource src → !VidAviFile VideoErr {
    : i size ( vid_source_size src )
    : ~ VidPager pg ( vid_pager_new )
    ? | != ( vid_pager_u32be pg src 0 ) ( _vd_fourcc `RIFF` ) != ( vid_pager_u32be pg src 8 ) ( _vd_fourcc `AVI ` ) {
        ^ ( __avi_no `not an AVI (no RIFF/AVI header)` )
    } {}
    : ( Vec VidAviStream ) streams ( vec_new [VidAviStream] )
    : ( Vec VidAviSpan ) movi ( vec_new [VidAviSpan] )
    : ~ ( Vec u ) strh ( vec_new [u] )
    : ~ i idx_off 0
    : ~ i idx_count 0
    : ~ i off 12
    ~ <= + off 8 size {
        : i id ( vid_pager_u32be pg src off )
        : i len ( vid_pager_u32le pg src + off 4 )
        : i body + off 8
        : i left - size body
        ? | == id ( _vd_fourcc `LIST` ) == id ( _vd_fourcc `RIFF` ) {
            : i what ( vid_pager_u32be pg src body )
            ? == what ( _vd_fourcc `movi` ) {
                // A file cut short, or one still being written (length 0),
                // has its packets up to where it ends.
                : i n ? | > len left == len 0 left len
                ( vec_push [VidAviSpan] movi @ VidAviSpan { + body 4 + body n } )
                = off + + body n & n 1
            } {
                // The other lists are walked into, which finds strh without
                // hard-coding the nesting.
                = off + body 4
            }
        } {
            ? == id ( _vd_fourcc `strh` ) {
                ? > len 4096 { ^ ( __avi_no `the AVI's stream header is not one` ) } {}
                = strh \ ( vid_source_take src body len )
            } {}
            ? & == id ( _vd_fourcc `strf` ) > ( vec_len [u] strh ) 0 {
                ? > len 1048576 { ^ ( __avi_no `the AVI's stream format is not one` ) } {}
                : ( Vec u ) strf \ ( vid_source_take src body len )
                ? < ( vec_len [VidAviStream] streams ) VID_AVI_MAX_STREAMS {
                    ( vec_push [VidAviStream] streams ( __avi_stream ( slice_from_vec [u] strh ) ( slice_from_vec [u] strf ) ) )
                } {}
                = strh ( vec_new [u] )
            } {}
            ? & == id ( _vd_fourcc `idx1` ) == idx_off 0 {
                = idx_off body
                = idx_count / ? > len left left len 16
            } {}
            ? > len left { break } {}
            = off + + body len & len 1
        }
    }
    ? . pg failed { ^ @ !VidAviFile VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } } } {}
    ? == ( vec_len [VidAviSpan] movi ) 0 { ^ ( __avi_no `no movi list in the AVI: it holds no packets` ) } {}
    : ( Vec VidAviCursor ) at ( vec_new [VidAviCursor] )
    ~ t streams {
        ( vec_push [VidAviCursor] at @ VidAviCursor { 0 . ( vec_at [VidAviSpan] movi 0 ) off . . t info start 0 } )
    }
    ^ @ !VidAviFile VideoErr { T @ VidAviFile { src size streams at movi idx_off idx_count pg ( vid_pager_new ) } }
}

// The packet chunk of stream `k` at or after the cursor. `c` is left behind
// it. F at the end.
@ __avi_step inout VidAviFile a i k inout VidAviCursor c → !?VidPacket VideoErr {
    : i block . ( vec_at [VidAviStream] . a streams k ) block
    : i align . ( vec_at [VidAviStream] . a streams k ) align
    : b all_key . ( vec_at [VidAviStream] . a streams k ) all_key
    // 'NN' of the chunk's name, in decimal
    : i want | << + 48 / k 10 8 + 48 % k 10
    ~ < . c span ( vec_len [VidAviSpan] . a movi ) {
        : VidAviSpan sp ( vec_at [VidAviSpan] . a movi . c span )
        ? > + . c off 8 . sp end {
            = . c span + . c span 1
            ? < . c span ( vec_len [VidAviSpan] . a movi ) { = . c off . ( vec_at [VidAviSpan] . a movi . c span ) off } {}
            continue
        } {}
        : i id ( vid_pager_u32be . a page . a src . c off )
        : i len ( vid_pager_u32le . a page . a src + . c off 4 )
        ? . . a page failed { ^ ( __avi_unread ) } {}
        // a 'rec ' list groups chunks: step inside it
        ? == id ( _vd_fourcc `LIST` ) { = . c off + . c off 12 continue } {}
        : i body + . c off 8
        ? > len - . sp end body {
            = . c span ( vec_len [VidAviSpan] . a movi )
            ^ @ !?VidPacket VideoErr { F ( vid_err_damaged `the AVI is cut short inside a packet` ) }
        } {}
        = . c off + + body len & len 1
        : i two & id 65535
        // dc compressed, db uncompressed, wb sound
        : b ours & == >> id 16 want | | == two 25699 == two 25698 == two 30562
        ? ours {
            // How long it lasts: a picture one tick, sound by its bytes, or
            // by the frames of compressed sound they make.
            : b sound == two 30562
            : i lasts ? & sound > block 0 / len block ? & sound > align 0 / + len - align 1 align 1
            : i pts . c n
            = . c n + . c n lasts
            : b key | all_key ( __avi_is_key a k want pts c )
            ? & ! all_key . . a idx_page failed { ^ ( __avi_unread ) } {}
            ? > len 0 {
                ^ ( vid_some_packet @ VidPacket { k body len pts pts lasts key F F 0 } )
            } {}
        } {}
    }
    ^ ( vid_no_packet )
}

@ __avi_unread → !?VidPacket VideoErr {
    ^ @ !?VidPacket VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } }
}

// Whether idx1 marks the packet the cursor just passed as a key packet: the
// next entry of this stream. With no idx1 only the first packet is known to
// be one.
@ __avi_is_key inout VidAviFile a i k i want i pts inout VidAviCursor c → b {
    ? == . a idx_count 0 { ^ == pts . . ( vec_at [VidAviStream] . a streams k ) info start } {}
    ~ < . c idx . a idx_count {
        : i e + . a idx_off * . c idx 16
        = . c idx + . c idx 1
        : i id ( vid_pager_u32be . a idx_page . a src e )
        ? == >> id 16 want { ^ != 0 & ( vid_pager_u32le . a idx_page . a src + e 4 ) 16 } {}
    }
    ^ F
}

% VidDemuxer VidAviFile {
    @ vid_demux_name VidAviFile self → s { ^ `avi` }
    @ vid_demux_streams VidAviFile self → i { ^ ( vec_len [VidAviStream] . self streams ) }
    @ vid_demux_info VidAviFile self i k → VidStream { ^ . ( vec_at [VidAviStream] . self streams k ) info }
    @ vid_demux_setup VidAviFile self i k i n → VidStream { ^ . ( vec_at [VidAviStream] . self streams k ) info }
    @ vid_demux_next inout VidAviFile self i k → !?VidPacket VideoErr {
        : ~ VidAviCursor c ( vec_at [VidAviCursor] . self at k )
        : !?VidPacket VideoErr r ( __avi_step self k c )
        // after a failed read the packet is still to come
        : b unread ?? r { T _ → F F e → ?? e { VideoIo _ → T _ → F } }
        ? ! unread { ( vec_put [VidAviCursor] . self at k c ) } {}
        ^ r
    }
    @ vid_demux_tell VidAviFile self i k → VidPlace {
        : VidAviCursor c ( vec_at [VidAviCursor] . self at k )
        ^ @ VidPlace { . c span . c off . c n . c idx 0 0 0 0 0 0 0 0 }
    }
    @ vid_demux_go inout VidAviFile self i k VidPlace p → v {
        ( vid_pager_retry . self page )
        ( vid_pager_retry . self idx_page )
        ( vec_put [VidAviCursor] . self at k @ VidAviCursor { . p a . p b . p c . p d } )
    }
    @ vid_demux_index inout VidAviFile self i k i pts → ?VidPlace { ^ @ ?VidPlace { F } }
    @ vid_demux_read inout VidAviFile self VidPacket p → !( Vec u ) VideoErr { ^ ( vid_source_take . self src . p off . p size ) }
}
