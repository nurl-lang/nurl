// packages/video/tests/units.nu — the parts every container and codec
// stand on, checked against values worked out by hand. One line a check,
// FAIL where one is wrong; exits 1 then.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/core.nu`
$ `../src/err.nu`
$ `../src/timebase.nu`
$ `../src/source.nu`
$ `../src/sparse.nu`
$ `../src/demux.nu`
$ `../src/frame.nu`
$ `../src/h264_edge.nu`
$ `../src/convert.nu`
$ `../src/reader.nu`
$ `../src/mjpeg.nu`
$ `../src/h264.nu`

: Tally { i bad }

@ is inout Tally t s what i got i want → v {
    ( nurl_print ? == got want `  ok   ` `  FAIL ` )
    ( nurl_print what )
    ? != got want {
        ( nurl_print `: ` ) ( nurl_print ( nurl_str_int got ) )
        ( nurl_print `, wanted ` ) ( nurl_print ( nurl_str_int want ) )
        = . t bad + . t bad 1
    } {}
    ( nurl_print `\n` )
}

@ times inout Tally t → v {
    ( nurl_print `time\n` )
    : VidTimebase ntsc ( vid_timebase 1001 30000 )
    : VidTimebase ms ( vid_timebase 1 1000 )
    : VidTimebase tick ( vid_timebase 1 90000 )
    ( is t `lowest terms` . ( vid_timebase 50 100 ) den 2 )
    ( is t `no usable fraction is 1/1` + . ( vid_timebase 0 5 ) num . ( vid_timebase 0 5 ) den 2 )
    ( is t `frame 30 000 of 29.97 is 1001 s` ( vid_ts_rescale 30000 ntsc ms ) 1001000 )
    ( is t `one 90 kHz tick rounds to 0 ms` ( vid_ts_rescale 1 tick ms ) 0 )
    ( is t `half rounds away from zero` ( vid_ts_scale 1 1 2 ) 1 )
    ( is t `and below zero too` ( vid_ts_scale -1 1 2 ) -1 )
    ( is t `a third rounds down` ( vid_ts_scale 1 1 3 ) 0 )
    ( is t `no timestamp stays none` ( vid_ts_rescale VID_TS_NONE tick ms ) VID_TS_NONE )
    // 2^62 · 3 / 7 needs the 128-bit product
    ( is t `past 64 bits on the way` ( vid_ts_scale 4611686018427387904 3 7 ) 1976436865040309102 )
    ( is t `a result past the range is held` ( vid_ts_scale 4611686018427387904 9 1 ) 9223372036854775807 )
    : ~ i wrong 0
    : ~ i k 0
    ~ < k 100000 {
        ? != k ( vid_ts_from_ns ( vid_ts_to_ns k ntsc ) ntsc ) { = wrong + wrong 1 } {}
        = k + k 7
    }
    ( is t `to nanoseconds and back` wrong 0 )
}

@ indexes inout Tally t → v {
    ( nurl_print `the sparse index\n` )
    : ~ ( VidSparse i ) l ( vid_sparse_new [i] )
    ( is t `empty` ?? ( vid_sparse_find [i] l 5 ) { T _ → 1 F → 0 } 0 )
    : ~ i k 0
    ~ < k 1000000 { ( vid_sparse_note [i] l k * k 2 ) = k + k 1 }
    : i held ( vec_len [i] . l at )
    ( is t `never more than SPARSE_MAX` ? < held VID_SPARSE_MAX 1 0 1 )
    ( is t `and at least a quarter of that` ? >= * held 4 VID_SPARSE_MAX 1 0 1 )
    : ~ i far 0
    : ~ i wrong 0
    = k 0
    ~ < k 1000000 {
        ?? ( vid_sparse_find [i] l k ) {
            T c → {
                : i at / c 2
                ? > at k { = wrong + wrong 1 } {}
                ? > - k at far { = far - k at } {}
            }
            F → { = wrong + wrong 1 }
        }
        = k + k 997
    }
    ( is t `always one at or before` wrong 0 )
    ( is t `less than one step away` ? < far . l every 1 0 1 )
    // places that lie far apart from the start, as timestamps do
    : ~ ( VidSparse i ) w ( vid_sparse_new [i] )
    = k 0
    ~ < k 100000 { ( vid_sparse_note [i] w * k 512 k ) = k + k 1 }
    : ~ i most 0
    : ~ i least 1000000000
    = k 1
    ~ < k ( vec_len [i] . w at ) {
        : i gap - ( vec_at [i] . w at k ) ( vec_at [i] . w at - k 1 )
        ? > gap most { = most gap } {}
        ? < gap least { = least gap } {}
        = k + k 1
    }
    ( is t `evenly apart over all of it` ? <= most * least 2 1 0 1 )
}

@ sources inout Tally t → v {
    ( nurl_print `reading\n` )
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k 10000 { ( vec_push [u] data # u & k 255 ) = k + k 1 }
    : %VidSource src ( vid_source_bytes data )
    : ~ VidPager p ( vid_pager_new )
    ( is t `big-endian` ( vid_pager_u32be p src 1 ) 16909060 )
    ( is t `little-endian` ( vid_pager_u32le p src 1 ) 67305985 )
    ( is t `across a page's end` ( vid_pager_u32be p src 4094 ) 4278124545 )
    ( is t `back again` ( vid_pager_u16be p src 0 ) 1 )
    ( is t `the last byte` ( vid_pager_u8 p src 9999 ) 15 )
    ( is t `half past the end` ( vid_pager_u32be p src 9998 ) 235864064 )
    ( is t `past the end` ( vid_pager_u64be p src 20000 ) 0 )
    ( is t `before the start` ( vid_pager_u32be p src -4 ) 0 )
    ( is t `a run` ?? ( vid_source_take src 9990 10 ) { T v → ( vec_len [u] v ) F _ → -1 } 10 )
    ( is t `one byte too many` ?? ( vid_source_take src 9990 11 ) { T v → ( vec_len [u] v ) F _ → -1 } -1 )
    ( is t `a length that wraps` ?? ( vid_source_take src 10 9223372036854775807 ) { T v → ( vec_len [u] v ) F _ → -1 } -1 )
}

// A 4 × 2 frame of 10 bits, 4:2:0, its luma plane one sample in.
@ deep → VidFrame {
    : ( Vec u ) buf ( vec_zeroed [u] 40 )
    : ( Slice u ) s ( slice_from_vec [u] buf )
    : ~ i k 0
    ~ < k 12 { ( slice_put_u16_le s * k 2 * k 80 ) = k + k 1 }
    ( slice_put_u16_le s 24 512 ) ( slice_put_u16_le s 26 512 )
    ( slice_put_u16_le s 32 512 ) ( slice_put_u16_le s 34 512 )
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per 24 ) ( vec_push [i] per 8 ) ( vec_push [i] per 8 )
    : ~ ( FrontWriter u ) w ( front_new [u] buf 1 per )
    ( front_publish [u] w 1 )
    ^ @ VidFrame {
        ( front_reader [u] w )
        @ VidLayout { 3 10 1 1 @ VidPlane { 0 2 12 4 2 } @ VidPlane { 1 0 4 2 1 } @ VidPlane { 2 0 4 2 1 } ( vid_plane_none ) }
        4 2 0 1 ( vid_timebase 1 25 ) 1 F 1 1 @ VidColour { 1 2 2 T } 0 T F F
    }
}

// A file somebody cuts while it is read: `left` bytes are still there.
: Cut { ( Arc ( Vec u ) ) data Atomic left }

% VidSource Cut {
    @ vid_source_size Cut self → i { ^ ( vec_len [u] ( arc_get [( Vec u )] . self data ) ) }
    @ vid_source_read Cut self ( Slice u ) dst i off → !i VideoErr {
        : i left - ( atomic_load . self left ) off
        ? <= left 0 { ^ @ !i VideoErr { T 0 } } {}
        : i n ? < left ( slice_len [u] dst ) left ( slice_len [u] dst )
        ^ @ !i VideoErr { T ( slice_copy [u] dst ( slice_window [u] ( slice_from_vec [u] ( arc_get [( Vec u )] . self data ) ) off n ) ) }
    }
}

@ frames_left inout VidReader r → i {
    : ~ i n 0
    ~ T { ?? ( vid_next r ) { T f → { ?? f { T _ → { = n + n 1 } F → { ^ n } } } F _ → { ^ n } } }
    ^ n
}

// A source that became shorter than it was when its size was asked.
: Shrunk { i size }

% VidSource Shrunk {
    @ vid_source_size Shrunk self → i { ^ . self size }
    @ vid_source_read Shrunk self ( Slice u ) dst i off → !i VideoErr {
        : i left - 100 off
        ^ @ !i VideoErr { T ? < left 0 0 ? < left ( slice_len [u] dst ) left ( slice_len [u] dst ) }
    }
}

@ shrinking inout Tally t → v {
    ( nurl_print `files that are not whole\n` )
    : ~ VidPager p ( vid_pager_new )
    : %VidSource whole ( dyn VidSource @ Shrunk { 100 } )
    : i _a ( vid_pager_u32be p whole 90 )
    ( is t `a short last page is no failure` ? . p failed 1 0 0 )
    : %VidSource cut ( dyn VidSource @ Shrunk { 10000 } )
    : ~ VidPager q ( vid_pager_new )
    : i _b ( vid_pager_u32be q cut 5000 )
    ( is t `bytes that went away are one` ? . q failed 1 0 1 )

    // An AVI that does not say how long it is, cut off in the middle.
    : ( Vec u ) clip ?? ( read_file_bytes `tests/data/mjpeg_422.avi` ) { T b → b F _ → ( vec_new [u] ) }
    : ~ i at 0
    ~ & < at 4096 != ( _vd_be32 ( slice_from_vec [u] clip ) at ) ( _vd_fourcc `strh` ) { = at + at 1 }
    : ~ i k 0
    ~ < k 4 { ( vec_put [u] clip + + at 40 k # u 0 ) = k + k 1 }
    // and one that is cut only after it was opened
    : Atomic left ( atomic_new ( vec_len [u] clip ) )
    : %VidSource cutting ( dyn VidSource @ Cut { ( arc_new [( Vec u )] ( vec_clone [u] clip ) ) ( Atomic_share left ) } )
    ( vec_truncate [u] clip 12000 )
    : ~ VidCodecs all ( vid_codecs_new )
    ( vid_codecs_add all ( vid_mjpeg_codec ) )
    ?? ( vid_reader ( vid_source_bytes clip ) all 1 ) {
        F _ → { ( is t `the cut AVI opens` 0 1 ) }
        T got → {
            : ~ VidReader r got
            ( is t `the packets that are whole are its length` ?? ( vid_length r ) { T n → n F _ → -1 } 5 )
            ( is t `its first frames all the same` ? > ( frames_left r ) 3 1 0 1 )
        }
    }
    : ~ VidCodecs again ( vid_codecs_new )
    ( vid_codecs_add again ( vid_mjpeg_codec ) )
    ?? ( vid_reader cutting again 1 ) {
        F _ → { ( is t `the AVI opens` 0 1 ) }
        T got → {
            : ~ VidReader r got
            ( atomic_store left 12000 )
            ( is t `cut since: no length` ?? ( vid_length r ) { T n → n F _ → -1 } -1 )
            ( is t `its first frames all the same` ? > ( frames_left r ) 3 1 0 1 )
        }
    }
}

// A file that cannot be read from `bad` on.
: Worn { ( Vec u ) data Atomic bad }

% VidSource Worn {
    @ vid_source_size Worn self → i { ^ ( vec_len [u] . self data ) }
    @ vid_source_read Worn self ( Slice u ) dst i off → !i VideoErr {
        ? >= off ( atomic_load . self bad ) { ^ @ !i VideoErr { F @ VideoErr { VideoIo ( string_from `worn` ) } } } {}
        : i left - ( vec_len [u] . self data ) off
        : i n ? < left ( slice_len [u] dst ) left ( slice_len [u] dst )
        ^ @ !i VideoErr { T ( slice_copy [u] dst ( slice_window [u] ( slice_from_vec [u] . self data ) off n ) ) }
    }
}

// An AVI whose index cannot be read. Its picture needs it to tell key
// packets, being in a codec that has others; its sound does not.
@ no_index inout Tally t → v {
    : ( Vec u ) clip ?? ( read_file_bytes `tests/data/mjpeg_pcm.avi` ) { T b → b F _ → ( vec_new [u] ) }
    : ~ i index -1
    : ~ i k 0
    ~ < + k 4 ( vec_len [u] clip ) {
        : i name ( _vd_be32 ( slice_from_vec [u] clip ) k )
        ? & < k 4096 == name ( _vd_fourcc `MJPG` ) {
            : ( Slice u ) c ( slice_from_vec [u] clip )
            ( slice_put [u] c k # u 88 ) ( slice_put [u] c + k 1 # u 86 ) ( slice_put [u] c + k 2 # u 73 ) ( slice_put [u] c + k 3 # u 68 )
        } {}
        ? == name ( _vd_fourcc `idx1` ) { = index k } {}
        = k + k 1
    }
    : Atomic bad ( atomic_new ( vec_len [u] clip ) )
    ?? ( vid_demux_open ( dyn VidSource @ Worn { clip ( Atomic_share bad ) } ) ) {
        F _ → { ( is t `the AVI with an index opens` 0 1 ) }
        T got → {
            : ~ % VidDemuxer d got
            // (a page begins 64 bytes before what is asked for)
            ( atomic_store bad - index 64 )
            ( is t `no index: its picture says so` ?? ( vid_demux_next d 0 ) { T _ → 0 F e → ?? e { VideoIo _ → 1 _ → 0 } } 1 )
            : VidPlace start ( vid_demux_tell d 0 )
            : ~ i n 0
            : ~ b more T
            ~ more {
                ?? ( vid_demux_next d 1 ) {
                    T p → { ?? p { T _ → { = n + n 1 } F → { = more F } } }
                    F _ → { = n -1 = more F }
                }
            }
            ( is t `its sound comes all the same` ? > n 3 1 0 1 )
            ( is t `and is known to be over` . ( vid_demux_tell d 1 ) a 1 )
            : b _again ?? ( vid_demux_next d 0 ) { T _ → T F _ → F }
            ( is t `the picture is where it was` . ( vid_demux_tell d 0 ) b . start b )
        }
    }
}

// The frames that come, and 1 behind them where a file that cannot be read is
// told, 2 for any other error.
@ ending inout VidReader r → i {
    : ~ i n 0
    ~ T {
        ?? ( vid_next r ) {
            T got → { ?? got { T _ → { = n + n 1 } F → { ^ * 10 n } } }
            F e → { ^ + * 10 n ?? e { VideoIo _ → 1 _ → 2 } }
        }
    }
    ^ n
}

// A disk that fails in the middle of a video is not the video's end.
@ worn inout Tally t s path i threads i some → v {
    ( nurl_print path ) ( nurl_print `\n` )
    : ( Vec u ) clip ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) }
    // where the packet in the middle is
    : ~ i middle 0
    ?? ( vid_demux_open ( vid_source_bytes ( vec_clone [u] clip ) ) ) {
        F _ → {}
        T got → {
            : ~ % VidDemuxer d got
            : ~ i k 0
            ~ < k 6 {
                ?? ( vid_demux_next d ( vid_demux_video d ) ) { T p → { ?? p { T one → { = middle . one off } F → {} } } F _ → {} }
                = k + k 1
            }
        }
    }
    : Atomic bad ( atomic_new ( vec_len [u] clip ) )
    : ~ VidCodecs all ( vid_codecs_new )
    ( vid_codecs_add all ( vid_mjpeg_codec ) )
    ?? ( vid_reader ( dyn VidSource @ Worn { clip ( Atomic_share bad ) } ) all threads ) {
        F _ → { ( is t `it opens` 0 1 ) }
        T got → {
            : ~ VidReader r got
            ? > some 0 { ?? ( vid_spread r some ) { T _ → {} F _ → { ( is t `a selection` 0 1 ) } } } {}
            ( atomic_store bad middle )
            : i end ( ending r )
            ( is t `a file that cannot be read is an error, not the end` % end 10 1 )
            ( is t `after frames there were` ? & > end 10 < end 60 1 0 1 )
            ( is t `and again when asked again` ( ending r ) 1 )
        }
    }
}

// How many packets there are in a file whose disk fails from byte `bad` on, once
// it is open; -1 where that is said.
@ drained ( Vec u ) clip i bad → i {
    : Atomic from ( atomic_new ( vec_len [u] clip ) )
    ?? ( vid_demux_open ( dyn VidSource @ Worn { ( vec_clone [u] clip ) ( Atomic_share from ) } ) ) {
        F _ → { ^ -1 }
        T got → {
            : ~ % VidDemuxer d got
            ( atomic_store from bad )
            : ~ i n 0
            ~ T { ?? ( vid_demux_next d ( vid_demux_video d ) ) { T p → { ?? p { T _ → { = n + n 1 } F → { ^ n } } } F _ → { ^ -1 } } }
            ^ n
        }
    }
}

// …wherever it begins to.
@ worn_anywhere inout Tally t s path → v {
    ( nurl_print path ) ( nurl_print `\n` )
    : ( Vec u ) clip ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) }
    : i whole ( drained clip ( vec_len [u] clip ) )
    : ~ i short 0
    : ~ i bad 0
    ~ < bad ( vec_len [u] clip ) {
        : i n ( drained clip bad )
        ? & >= n 0 != n whole { = short + short 1 } {}
        = bad + bad 16
    }
    ( is t `packets there are` ? > whole 0 1 0 1 )
    ( is t `ends that are failures` short 0 )
}

// Which field of a frame is said to be first: of the first four frames of a
// file, a digit each.
@ woven inout Tally t s path i want → v {
    : ~ VidCodecs all ( vid_codecs_new )
    ( vid_codecs_add all ( vid_h264_codec ) )
    : ( Vec u ) clip ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) }
    : ~ i got 0
    ?? ( vid_reader ( vid_source_bytes clip ) all 2 ) {
        F _ → { = got -1 }
        T opened → {
            : ~ VidReader r opened
            : ~ i k 0
            ~ < k 4 {
                ?? ( vid_next r ) { T one → { ?? one { T f → { = got + * 10 got . f fields } F → {} } } F _ → {} }
                = k + k 1
            }
        }
    }
    ( nurl_print path ) ( nurl_print `\n` )
    ( is t `the order of its fields` got want )
}

@ frames inout Tally t → v {
    ( nurl_print `frames\n` )
    : VidFrame f ( deep )
    ( is t `upright width` ( vid_frame_width f ) 2 )
    ( is t `upright height` ( vid_frame_height f ) 4 )
    : VidFrameView v ( vid_frame_view f )
    : ( Slice u ) y ( vid_frame_plane v 0 )
    ( is t `a plane starts at its first visible sample` ( slice_u16_le y 0 ) 80 )
    ( is t `and ends at its last` ( slice_len [u] y ) 20 )
    ( is t `the next row` ( slice_u16_le y 12 ) 560 )
    // turned clockwise: the bottom left sample comes to the top left
    : Image im ( vid_frame_image f 0 )
    ( is t `turned size` + * . im width 10 . im height 24 )
    ( is t `10 bits to 8, turned` ( image_get im 0 0 1 ) 140 )
    ( is t `one more to the right` ( image_get im 1 0 1 ) 20 )
    : VidSize a ( vid_fit 1920 1080 1024 )
    ( is t `1080p within 1024` + * . a w 10000 . a h 10240576 )
    : VidSize b ( vid_fit 640 480 1024 )
    ( is t `never larger` + * . b w 10000 . b h 6400480 )
    : VidSize c ( vid_fit 9000 2 100 )
    ( is t `never nothing` . c h 1 )
    ( is t `too wide a picture` ? ( vid_size_ok 16385 2 ) 1 0 0 )
    ( is t `too many samples` ? ( vid_size_ok 16384 16385 ) 1 0 0 )
}

// The deblocking filter makes its sums of means of bytes. Here they are as
// the standard has them (8.7.2.3), for every two samples at an edge and many
// beside those.
@ edges inout Tally t → v {
    : ( Vec u ) cb ( vec_zeroed [u] 32 )
    : ( Vec u ) cr ( vec_zeroed [u] 32 )
    : ( Slice u ) a ( slice_from_vec [u] cb )
    : ( Slice u ) b ( slice_from_vec [u] cr )
    : v128 all ( nurl_v128_bcast8 255 )
    : ( Vec i ) want ( vec_zeroed [i] 32 )
    : ~ i state 1
    : ~ i wrong 0
    : ~ i k 0
    ~ < k 65536 {
        : i p0 >> k 8
        : i q0 & k 255
        : i most % k 27
        : ~ i x 0
        ~ < x 16 {
            = state & + * state 1103515245 12345 2147483647
            // now and then as far apart as can be
            : i p1 ? == x 0 0 ? == x 1 255 & >> state 8 255
            : i q1 ? == x 0 255 ? == x 1 0 & >> state 16 255
            : ( Slice u ) o ? < x 8 a b
            : i at & x 7
            ( slice_put [u] o at # u p1 )
            ( slice_put [u] o + 8 at # u p0 )
            ( slice_put [u] o + 16 at # u q0 )
            ( slice_put [u] o + 24 at # u q1 )
            : i sum >> + + * 4 - q0 p0 - p1 q1 4 3
            : i step ? < sum - 0 most - 0 most ? > sum most most sum
            ( vec_put [i] want x + p0 step )
            ( vec_put [i] want + 16 x - q0 step )
            = x + x 1
        }
        ? > most 0 {
            ( _h4_edge_chroma a b 16 8 F @ H4Bounds { all all ( nurl_v128_bcast8 - most 1 ) all } F )
            = x 0
            ~ < x 16 {
                : ( Slice u ) o ? < x 8 a b
                : i at & x 7
                ? | != # i ( slice_at [u] o + 8 at ) ( byte_of ( vec_at [i] want x ) ) != # i ( slice_at [u] o + 16 at ) ( byte_of ( vec_at [i] want + 16 x ) ) { = wrong + wrong 1 } {}
                = x + x 1
            }
        } {}
        = k + k 1
    }
    ( is t `samples at an edge that are not what the formula says` wrong 0 )
}

@ byte_of i v → i { ^ ? < v 0 0 ? > v 255 255 v }

@ main → i {
    : ~ Tally t @ Tally { 0 }
    ( times t )
    ( indexes t )
    ( sources t )
    ( shrinking t )
    ( no_index t )
    : ~ i few 0
    ~ <= few 4 {
        ( worn t `tests/data/mjpeg_turned.mp4` 1 few )
        ( worn t `tests/data/mjpeg_turned.mp4` 3 few )
        ( worn t `tests/data/mjpeg_cues.mkv` 3 few )
        ( worn t `tests/data/mjpeg_pcm.avi` 3 few )
        = few + few 4
    }
    ( worn_anywhere t `tests/data/mjpeg_fragments.mp4` )
    ( worn_anywhere t `tests/data/mjpeg_edits.mp4` )
    ( woven t `tests/data/h264_high.mp4` 0 )
    ( woven t `tests/data/h264_fields.mp4` 1111 )
    ( woven t `tests/data/h264_pairs.mp4` 2222 )
    ( frames t )
    ( edges t )
    ^ ? > . t bad 0 1 0
}
