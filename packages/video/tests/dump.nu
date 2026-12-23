// packages/video/tests/dump.nu — what the package sees in a file, as text
// the test scripts compare with ffprobe, with a full decode or with an
// official checksum.
//
//   dump packets <file>            stream pts dts dur size key hidden
//   dump info    <file>            start length num den: the video's first
//                                  time and length in ticks of num/den s
//   dump frames  <file>            pts key damaged and the MD5 of the
//                                  visible samples, one line a frame
//   dump seek    <file> <pts>      the same, from the frame shown at pts on
//   dump at      <file> <pts> …    …only the frames shown at these times
//   dump spread  <file> <n>        …n frames spread over the video
//   dump raw     <file> <out>      every frame's visible samples, plane
//                                  after plane, as `-f rawvideo` writes them
//   dump rgb     <file> <maxside> <out>   the first frame as a PPM
//
// The first line of the frame modes is `size WxH turn R mirror M`; what was
// wrong on the way comes last, after `trouble`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash.nu`
$ `deps/image/src/core.nu`
$ `../src/err.nu`
$ `../src/timebase.nu`
$ `../src/source.nu`
$ `../src/demux.nu`
$ `../src/probe.nu`
$ `../src/frame.nu`
$ `../src/reader.nu`
$ `../src/convert.nu`
$ `../src/video.nu`

@ put_i i x → v { ( nurl_print ( nurl_str_int x ) ) ( nurl_print ` ` ) }

@ put_ts i t → v { ? == t VID_TS_NONE { ( nurl_print `N/A ` ) } { ( put_i t ) } }

@ packets s path → !i VideoErr {
    : ~ % VidDemuxer d \ ( vid_demux_open \ ( vid_source_file path ) )
    : ~ i k 0
    : ~ i total 0
    ~ < k ( vid_demux_streams d ) {
        : ~ b more T
        ~ more {
            ?? \ ( vid_demux_next d k ) {
                F → { = more F }
                T p → {
                    ( put_i k ) ( put_ts . p pts ) ( put_ts . p dts ) ( put_i . p dur ) ( put_i . p size )
                    ( nurl_print ? . p key `K` `_` )
                    ( nurl_print ? . p hidden ` hidden\n` `\n` )
                    = total + total 1
                }
            }
        }
        = k + k 1
    }
    ^ @ !i VideoErr { T total }
}

// The visible samples of every plane, rows packed.
@ samples VidFrame f ( Vec u ) out → v {
    : VidFrameView v ( vid_frame_view f )
    : i bytes ? > . . f layout depth 8 2 1
    : ~ i k 0
    ~ < k . . f layout planes {
        : VidPlane p ( vid_layout_plane . f layout k )
        : ( Slice u ) s ( vid_frame_plane v k )
        : ~ i y 0
        ~ < y . p height {
            ( bytes_extend_slice out ( slice_window [u] s * y . p stride * . p width bytes ) )
            = y + y 1
        }
        = k + k 1
    }
}

@ show_frame VidFrame f → v {
    : ( Vec u ) raw ( vec_new [u] )
    ( samples f raw )
    ( put_ts . f pts )
    ( nurl_print ? . f key `K ` `_ ` )
    ( nurl_print ? . f damaged `damaged ` `` )
    : String h ( md5_hex raw )
    ( nurl_print ( string_data h ) )
    ( nurl_print `\n` )
}

@ show_all inout VidReader r → !i VideoErr {
    : ~ i n 0
    ~ T {
        ?? \ ( vid_next r ) {
            F → { ^ @ !i VideoErr { T n } }
            T f → {
                ? == n 0 {
                    ( nurl_print `size ` ) ( nurl_print ( nurl_str_int . f width ) ) ( nurl_print `x` ) ( nurl_print ( nurl_str_int . f height ) )
                    ( nurl_print ` turn ` ) ( nurl_print ( nurl_str_int . f rotation ) )
                    ( nurl_print ? . f mirror ` mirror 1\n` ` mirror 0\n` )
                } {}
                ( show_frame f )
                = n + n 1
            }
        }
    }
    ^ @ !i VideoErr { T n }
}

@ write_raw inout VidReader r s path → !i VideoErr {
    ?? ( file_create path ) {
        F e → { ^ @ !i VideoErr { F ( vid_err_io `cannot write` e ) } }
        T out → {
            : ~ i n 0
            ~ T {
                ?? \ ( vid_next r ) {
                    F → { ^ @ !i VideoErr { T n } }
                    T f → {
                        : ( Vec u ) raw ( vec_new [u] )
                        ( samples f raw )
                        ?? ( file_write_chunk out raw ) { T _ → {} F e → { ^ @ !i VideoErr { F ( vid_err_io `cannot write` e ) } } }
                        = n + n 1
                    }
                }
            }
            ^ @ !i VideoErr { T n }
        }
    }
}

@ run → !i VideoErr {
    : s what ( nurl_argv 1 )
    : s path ( nurl_argv 2 )
    ? != 0 ( nurl_str_eq what `packets` ) { ^ ( packets path ) } {}
    : ~ VidReader r \ ( vid_open path )
    ? != 0 ( nurl_str_eq what `info` ) {
        : i length \ ( vid_length r )
        : VidStream f ( vid_info r )
        ( put_i . f start ) ( put_i length ) ( put_i . . f tb num ) ( put_i . . f tb den )
        ( nurl_print `\n` )
        ^ @ !i VideoErr { T 0 }
    } {}
    ? != 0 ( nurl_str_eq what `raw` ) {
        : i n \ ( write_raw r ( nurl_argv 3 ) )
        ( nurl_print ( nurl_str_int n ) ) ( nurl_print ` frames\n` )
    } {}
    ? != 0 ( nurl_str_eq what `rgb` ) {
        ?? \ ( vid_next r ) {
            F → {}
            T f → {
                : Image im ( vid_frame_image f ( nurl_str_to_int ( nurl_argv 3 ) ) )
                ?? ( write_file_bytes ( nurl_argv 4 ) ( ppm_encode im ) ) { T _ → {} F e → { ^ @ !i VideoErr { F ( vid_err_io `cannot write` e ) } } }
            }
        }
    } {}
    ? != 0 ( nurl_str_eq what `seek` ) { \ ( vid_seek r ( nurl_str_to_int ( nurl_argv 3 ) ) ) } {}
    ? != 0 ( nurl_str_eq what `spread` ) { \ ( vid_spread r ( nurl_str_to_int ( nurl_argv 3 ) ) ) } {}
    ? != 0 ( nurl_str_eq what `at` ) {
        : ( Vec i ) times ( vec_new [i] )
        : ~ i k 3
        ~ < k ( nurl_argc ) { ( vec_push [i] times ( nurl_str_to_int ( nurl_argv k ) ) ) = k + k 1 }
        ( vid_at r times )
    } {}
    ? & == 0 ( nurl_str_eq what `raw` ) == 0 ( nurl_str_eq what `rgb` ) { : i _n \ ( show_all r ) } {}
    ? > ( nurl_str_len ( vid_trouble r ) ) 0 {
        ( nurl_print `trouble ` )
        ( nurl_print ( vid_trouble r ) )
        ( nurl_print `\n` )
    } {}
    ^ @ !i VideoErr { T 0 }
}

@ main → i {
    ? < ( nurl_argc ) 3 { ( nurl_print `dump packets|frames|seek|at|spread|raw|rgb <file> …\n` ) ^ 2 } {}
    ?? ( run ) {
        T _ → { ^ 0 }
        F e → {
            : String m ( vid_err_text e )
            ( nurl_print `error ` ) ( nurl_print ( string_data m ) ) ( nurl_print `\n` )
            ^ 1
        }
    }
}
