// packages/video/src/mkv_track.nu — a track, from its TrackEntry element
// (RFC 9559, 5.1.4).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `avi.nu`
$ `ebml.nu`

: MkvTrack {
    VidStream info
    i number
    i each  // how long a frame lasts in ns, 0 when not said
    i delay  // ticks of the codec's own that come off every time
    ( Vec u ) prefix  // bytes every frame begins with, left out of the file
}

@ __mt_codec s id → s {
    ? != 0 ( nurl_str_eq id `V_MPEG4/ISO/AVC` ) { ^ `h264` } {}
    ? != 0 ( nurl_str_eq id `V_MPEGH/ISO/HEVC` ) { ^ `hevc` } {}
    ? != 0 ( nurl_str_eq id `V_AV1` ) { ^ `av1` } {}
    ? != 0 ( nurl_str_eq id `V_VP9` ) { ^ `vp9` } {}
    ? != 0 ( nurl_str_eq id `V_VP8` ) { ^ `vp8` } {}
    ? != 0 ( nurl_str_eq id `V_MJPEG` ) { ^ `mjpeg` } {}
    ? != 0 ( nurl_str_eq id `V_MPEG2` ) { ^ `mpeg2video` } {}
    ? != 0 ( nurl_str_eq id `V_MPEG1` ) { ^ `mpeg1video` } {}
    ? != 0 ( nurl_str_eq id `V_THEORA` ) { ^ `theora` } {}
    ? != 0 ( nurl_str_eq id `V_PRORES` ) { ^ `prores` } {}
    ? != 0 ( nurl_str_eq id `V_FFV1` ) { ^ `ffv1` } {}
    ? != 0 ( nurl_str_starts id `V_MPEG4/ISO/` ) { ^ `mpeg4` } {}
    ? != 0 ( nurl_str_starts id `A_AAC` ) { ^ `aac` } {}
    ? != 0 ( nurl_str_eq id `A_OPUS` ) { ^ `opus` } {}
    ? != 0 ( nurl_str_eq id `A_VORBIS` ) { ^ `vorbis` } {}
    ? != 0 ( nurl_str_eq id `A_MPEG/L3` ) { ^ `mp3` } {}
    ? != 0 ( nurl_str_eq id `A_MPEG/L2` ) { ^ `mp2` } {}
    ? != 0 ( nurl_str_eq id `A_AC3` ) { ^ `ac3` } {}
    ? != 0 ( nurl_str_eq id `A_EAC3` ) { ^ `eac3` } {}
    ? != 0 ( nurl_str_eq id `A_FLAC` ) { ^ `flac` } {}
    ? != 0 ( nurl_str_eq id `A_ALAC` ) { ^ `alac` } {}
    ? != 0 ( nurl_str_starts id `A_DTS` ) { ^ `dts` } {}
    ? != 0 ( nurl_str_starts id `A_PCM/INT/` ) { ^ `pcm` } {}
    ? != 0 ( nurl_str_starts id `A_PCM/FLOAT/` ) { ^ `pcm_float` } {}
    ^ ``
}

@ __mt_text inout VidPager p %VidSource src EbmlItem e → String {
    : String t ( string_new )
    : ~ i at . e body
    ~ & < at . e end < ( string_len t ) 64 {
        : i c ( vid_pager_u8 p src at )
        ? == c 0 { ^ t } {}
        ( string_push_char t ? | < c 32 > c 126 46 c )
        = at + at 1
    }
    ^ t
}

// A setup is a few hundred bytes; more than this is damage.
@ __mt_bytes %VidSource src EbmlItem e → !( Vec u ) VideoErr {
    ? > - . e end . e body 1048576 { ^ @ !( Vec u ) VideoErr { F ( vid_err_damaged `the decoder setup in the file is not one` ) } } {}
    ^ ( vid_source_take src . e body - . e end . e body )
}

@ __mt_colour inout VidPager p %VidSource src EbmlItem e → VidColour {
    : ~ VidColour c ( vid_colour_unknown )
    : ~ EbmlItem x ( _eb_item p src . e body . e end )
    ~ != . x id 0 {
        ? == . x id 21937 { = . c matrix ( _eb_uint p src x ) } {}  // 55B1
        ? == . x id 21945 { = . c full == 2 ( _eb_uint p src x ) } {}  // 55B9
        ? == . x id 21946 { = . c transfer ( _eb_uint p src x ) } {}  // 55BA
        ? == . x id 21947 { = . c primaries ( _eb_uint p src x ) } {}  // 55BB
        = x ( _eb_item p src . x end . e end )
    }
    ^ c
}

// A flat picture's pose: rolled counterclockwise by quarter turns, and seen
// from behind when it is turned about its upright axis.
@ __mt_pose inout VidPager p %VidSource src EbmlItem e inout VidStream f → v {
    : ~ EbmlItem x ( _eb_item p src . e body . e end )
    ~ != . x id 0 {
        ? == . x id 30325 {  // 7675 ProjectionPoseRoll
            : i roll ( _eb_float p src x )
            : i quarter / + + roll 720 45 90
            ? & >= roll -180 <= roll 180 { = . f rotation & - 16 quarter 3 } {}
        } {}
        ? == . x id 30323 {  // 7673 ProjectionPoseYaw
            : i yaw ( _eb_float p src x )
            ? | == yaw 180 == yaw -180 { = . f mirror T } {}
        } {}
        = x ( _eb_item p src . x end . e end )
    }
}

@ __mt_video inout VidPager p %VidSource src EbmlItem e inout VidStream f → v {
    : ~ i show_w 0
    : ~ i show_h 0
    : ~ i unit 0
    : ~ i crop_w 0
    : ~ i crop_h 0
    : ~ EbmlItem x ( _eb_item p src . e body . e end )
    ~ != . x id 0 {
        : i id . x id
        ? == id 176 { = . f width ( _eb_uint p src x ) } {}  // B0 PixelWidth
        ? == id 186 { = . f height ( _eb_uint p src x ) } {}  // BA
        ? == id 21682 { = unit ( _eb_uint p src x ) } {}  // 54B2 DisplayUnit
        ? == id 21680 { = show_w ( _eb_uint p src x ) } {}  // 54B0
        ? == id 21690 { = show_h ( _eb_uint p src x ) } {}  // 54BA
        ? | == id 21708 == id 21725 { = crop_w + crop_w ( _eb_uint p src x ) } {}  // 54CC 54DD
        ? | == id 21674 == id 21691 { = crop_h + crop_h ( _eb_uint p src x ) } {}  // 54AA 54BB
        ? == id 21936 { = . f colour ( __mt_colour p src x ) } {}  // 55B0
        ? == id 30320 { ( __mt_pose p src x f ) } {}  // 7670 Projection
        = x ( _eb_item p src . x end . e end )
    }
    // The size it is shown at gives the shape of a pixel, unless its unit
    // (4) says nothing is known. All are held to what a picture can have.
    : i w - . f width crop_w
    : i h - . f height crop_h
    ? & & & > show_w 0 > show_h 0 & > w 0 > h 0 & != unit 4 & & < show_w 1048576 < show_h 1048576 & < w 1048576 < h 1048576 {
        : VidTimebase shape ( vid_timebase * show_w h * show_h w )
        = . f sar_num . shape num
        = . f sar_den . shape den
    } {}
}

@ __mt_audio inout VidPager p %VidSource src EbmlItem e inout VidStream f → v {
    = . f channels 1
    = . f rate 8000
    : ~ EbmlItem x ( _eb_item p src . e body . e end )
    ~ != . x id 0 {
        ? == . x id 181 { = . f rate ( _eb_float p src x ) } {}  // B5
        ? == . x id 159 { = . f channels ( _eb_uint p src x ) } {}  // 9F
        ? == . x id 25188 { = . f bits ( _eb_uint p src x ) } {}  // 6264
        = x ( _eb_item p src . x end . e end )
    }
}

// How a track is packed besides its codec: what was left out at the front of
// every frame, and of the decoder's setup. Anything else is named, and no
// decoder answers to that.
: MkvPacking { String codec ( Vec u ) frames ( Vec u ) setup }

@ __mt_packing inout VidPager p %VidSource src EbmlItem all → !MkvPacking VideoErr {
    : ~ MkvPacking out @ MkvPacking { ( string_new ) ( vec_new [u] ) ( vec_new [u] ) }
    : ~ EbmlItem one ( _eb_item p src . all body . all end )
    ~ != . one id 0 {
        : ~ EbmlItem x ( _eb_item p src . one body . one end )
        : ~ i algo 0
        : ~ i scope 1  // 1: every frame, 2: the setup
        : ~ b packed F
        : ~ ( Vec u ) front ( vec_new [u] )
        ~ != . x id 0 {
            ? == . x id 20530 { = scope ( _eb_uint p src x ) } {}  // 5032
            ? == . x id 20533 { = . out codec ( string_from `encrypted video` ) } {}  // 5035
            ? == . x id 20532 {  // 5034 ContentCompression
                = packed T
                : ~ EbmlItem y ( _eb_item p src . x body . x end )
                ~ != . y id 0 {
                    ? == . y id 16980 { = algo ( _eb_uint p src y ) } {}  // 4254
                    ? == . y id 16981 { = front \ ( __mt_bytes src y ) } {}  // 4255
                    = y ( _eb_item p src . y end . x end )
                }
            } {}
            = x ( _eb_item p src . x end . one end )
        }
        ? packed {
            ? != algo 3 { = . out codec ( string_from `compressed once more` ) } {
                ? != 0 & scope 1 { = . out frames ( vec_clone [u] front ) } {}
                ? != 0 & scope 2 { = . out setup front } {}
            }
        } {}
        = one ( _eb_item p src . one end . all end )
    }
    ^ @ !MkvPacking VideoErr { T out }
}

// One TrackEntry. `scale` is the length of a tick in nanoseconds.
@ _mkv_track inout VidPager p %VidSource src EbmlItem e i scale → !MkvTrack VideoErr {
    : ~ MkvTrack t @ MkvTrack { ( vid_stream_new @ VidStreamKind { VidIsOther } ( vid_timebase scale 1000000000 ) ) 0 0 0 ( vec_new [u] ) }
    : ~ VidStream f ( vid_stream_new @ VidStreamKind { VidIsOther } ( vid_timebase scale 1000000000 ) )
    // The parts come in any order, and what one means may hang on another.
    : ~ EbmlItem packing ( _eb_item p src . e end . e end )
    : ~ EbmlItem x ( _eb_item p src . e body . e end )
    ~ != . x id 0 {
        : i id . x id
        ? == id 215 { = . t number ( _eb_uint p src x ) } {}  // D7
        ? == id 131 {  // 83 TrackType
            : i kind ( _eb_uint p src x )
            = . f kind ? == kind 1 @ VidStreamKind { VidIsVideo } ? == kind 2 @ VidStreamKind { VidIsAudio } @ VidStreamKind { VidIsOther }
        } {}
        ? == id 134 { = . f tag ( __mt_text p src x ) } {}  // 86 CodecID
        ? == id 25506 { = . f setup \ ( __mt_bytes src x ) } {}  // 63A2
        ? == id 2352003 { = . t each ( _eb_uint p src x ) } {}  // 23E383
        ? == id 22186 { = . t delay ( vid_ts_scale ( _eb_uint p src x ) 1 scale ) } {}  // 56AA
        ? == id 224 { ( __mt_video p src x f ) } {}  // E0
        ? == id 225 { ( __mt_audio p src x f ) } {}  // E1
        ? == id 28032 { = packing x } {}  // 6D80
        = x ( _eb_item p src . x end . e end )
    }
    : MkvPacking packed \ ( __mt_packing p src packing )
    ? > ( vec_len [u] . packed setup ) 0 {
        : ( Vec u ) setup ( vec_clone [u] . packed setup )
        ( bytes_extend_bytes setup . f setup )
        = . f setup setup
    } {}
    = . f codec ( string_from ( __mt_codec ( string_data . f tag ) ) )
    // AVI's way in Matroska: a bitmap header whose fourcc says what it is
    ? & != 0 ( nurl_str_eq ( string_data . f tag ) `V_MS/VFW/FOURCC` ) >= ( vec_len [u] . f setup ) 40 {
        : i four ( _vd_be32 ( slice_from_vec [u] . f setup ) 16 )
        = . f codec ( string_from ( _vd_avi_codec four ) )
        = . f tag ( _vd_fourcc_text four )
        : i n - ( vec_len [u] . f setup ) 40
        : ( Vec u ) rest ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] . f setup ) 40 n ) )
        = . f setup rest
    } {}
    // A frame of more than a quarter of an hour, or a delay like it, is
    // not one.
    ? > . t each 1099511627776 { = . t each 0 } {}
    ? > . t delay 1099511627776 { = . t delay 0 } {}
    ? > ( string_len . packed codec ) 0 { = . f codec ( string_clone . packed codec ) } {}
    = . t prefix ( vec_clone [u] . packed frames )
    = . t info f
    ^ @ !MkvTrack VideoErr { T t }
}
