// packages/video/tests/h264_conf.nu — the MD5 of an H.264 stream's frames.
//
//   h264_conf <stream> [<out> [<threads>]]
//
// Reads a stream of bare NAL units (annex B), as the official conformance
// streams are, decodes it, and prints how many frames came out and the MD5
// of all their samples, plane after plane, a grey picture with chroma of 128
// as the reference decoder writes it. With <out>, unless that is `-`, it
// writes them there too.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/time.nu`
$ `../src/err.nu`
$ `../src/timebase.nu`
$ `../src/demux.nu`
$ `../src/frame.nu`
$ `../src/decode.nu`
$ `../src/h264.nu`

@ samples VidFrame f ( Vec u ) out → v {
    : VidFrameView v ( vid_frame_view f )
    : ~ i k 0
    ~ < k . . f layout planes {
        : VidPlane p ( vid_layout_plane . f layout k )
        : ( Slice u ) s ( vid_frame_plane v k )
        : ~ i y 0
        ~ < y . p height { ( bytes_extend_slice out ( slice_window [u] s * y . p stride . p width ) ) = y + y 1 }
        = k + k 1
    }
    ? == . . f layout planes 1 {
        : ~ i n * 2 * / + . f width 1 2 / + . f height 1 2
        ~ > n 0 { ( vec_push [u] out # u 128 ) = n - n 1 }
    } {}
}

@ say VideoErr e → v {
    : String m ( vid_err_text e )
    ( nurl_eprint ( string_data m ) ) ( nurl_eprint `\n` )
}

@ run s path s to i threads → !i VideoErr {
    : ( Vec u ) data ?? ( read_file_bytes path ) { T b → b F _ → ( vec_new [u] ) }
    : ~ VidStream f ( vid_stream_new @ VidStreamKind { VidIsVideo } ( vid_timebase 1 25 ) )
    = . f counted T
    : ~ % VidDecoder d \ ( vid_codec_open ( vid_h264_codec ) f threads )
    : ( Vec u ) out ( vec_new [u] )
    : i t0 ( monotonic_ns )
    ?? ( vid_decode_feed d @ VidPacket { 0 0 0 0 0 1 T F F 0 } data ) { T _ → {} F e → { ( say e ) } }
    : ~ i n 0
    : ~ b drained F
    : ~ b more T
    ~ more {
        ?? ( vid_decode_next d ) {
            F e → { ( say e ) }
            T got → {
                ?? got {
                    F → { ? drained { = more F } { = drained T ( vid_decode_drain d ) } }
                    T frame → { ( samples frame out ) = n + n 1 }
                }
            }
        }
    }
    : i t1 ( monotonic_ns )
    : String h ( md5_hex out )
    ( nurl_print ( nurl_str_int n ) ) ( nurl_print ` ` ) ( nurl_print ( string_data h ) ) ( nurl_print ` ` )
    ( nurl_print ( nurl_str_int / - t1 t0 1000000 ) ) ( nurl_print ` ms\n` )
    ? & > ( nurl_str_len to ) 0 == 0 ( nurl_str_eq to `-` ) { ?? ( write_file_bytes to out ) { T _ → {} F _ → {} } } {}
    ^ @ !i VideoErr { T n }
}

@ main → i {
    ? < ( nurl_argc ) 2 { ( nurl_print `h264_conf <stream> [<out> [<threads>]]\n` ) ^ 2 } {}
    : i threads ? > ( nurl_argc ) 3 ( nurl_str_to_int ( nurl_argv 3 ) ) 1
    ^ ?? ( run ( nurl_argv 1 ) ? > ( nurl_argc ) 2 ( nurl_argv 2 ) `` threads ) { T _ → 0 F e → { ( say e ) 1 } }
}
