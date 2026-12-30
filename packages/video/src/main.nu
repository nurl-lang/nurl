// packages/video/src/main.nu — the `video` CLI.
//
//   video frames <file> [--fps n] [--out dir] [--quiet]
//   video join   <dir | images…> --out <file> [--fps n] [--quality q]
//   video join   <dir | images…> --out <file> [--fps n] --crf q [--audio file.wav]
//   video probe  <file>
//
// `frames` extracts JPEG frames from a video, in pure NURL where the
// package reads the file and through ffmpeg when it is installed where it
// does not. `join` makes a video of images, Motion JPEG or, with --crf or
// --audio, H.264 with sound. `probe` opens a file and says what is in it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `probe.nu`
$ `video.nu`
$ `join.nu`

// Kept in step with nurl.toml by the test suite, which compares the two.
@ __vc_version → v { ( nurl_print `video ` ) ( nurl_print ( pkg_version ) ) ( nurl_print `\n` ) }

@ __vc_usage → i {
    ( nurl_print `video — frames out of a video file, and into one\n\n` )
    ( nurl_print `usage: video frames <file> [--fps n] [--out dir] [--quiet]\n` )
    ( nurl_print `       video join   <dir | images...> --out <file> [--fps n] [--quality q]\n` )
    ( nurl_print `       video join   <dir | images...> --out <file.mp4> [--fps n] --crf q [--audio sound.wav]\n` )
    ( nurl_print `       video probe  <file>\n\n` )
    ( nurl_print `  frames   write every sampled frame as a JPEG, 000000.jpg on,\n` )
    ( nurl_print `           into --out (default: <video>_frames/ next to the file)\n` )
    ( nurl_print `  join     write images as a Motion JPEG video, .mp4, .mov or .avi: those\n` )
    ( nurl_print `           named, or a directory's in the order of their names; with\n` )
    ( nurl_print `           --crf or --audio an H.264 one, .mp4, .m4v or .mov\n` )
    ( nurl_print `  probe    say what is in the file: streams, codecs, size, rate, length\n\n` )
    ( nurl_print `options:\n` )
    ( nurl_print `  --fps <n>    frames per second to keep, or to show (default 10)\n` )
    ( nurl_print `  --out <...>  where the frames go, or the video\n` )
    ( nurl_print `               (join: also a fraction, 24000/1001)\n` )
    ( nurl_print `  --quality <q>  of the pictures in a Motion JPEG video, 1 to 100 (default 90)\n` )
    ( nurl_print `  --crf <q>    H.264 at this quality, 1 to 51, lower is better (default 21)\n` )
    ( nurl_print `  --audio <wav>  sound for an H.264 video, as AAC\n` )
    ( nurl_print `  --kbps <n>   …at so many kbit/s (default 96 a channel)\n` )
    ( nurl_print `  --quiet, -q  no progress line\n` )
    ( nurl_print `  --version    print the version\n` )
    ( nurl_print `  --help, -h   this\n\n` )
    ( nurl_print `Motion JPEG and H.264 in AVI, MP4, MOV and Matroska need nothing\n` )
    ( nurl_print `installed; any other video is handed to ffmpeg when it is on PATH.\n` )
    ^ 2
}

@ __vc_streq s a s b → b { ^ == 0 ( nurl_str_cmp a b ) }

@ __vc_frames → i {
    : ~ s file ``
    : ~ s out ``
    : ~ i fps 10
    : ~ i verbose 1
    : ~ i bad 0
    : i argc ( nurl_argc )
    : ~ i i0 2
    ~ & == bad 0 < i0 argc {
        : s a ( nurl_argv i0 )
        : b wants | ( __vc_streq a `--fps` ) ( __vc_streq a `--out` )
        ? & wants >= + i0 1 argc {
            ( nurl_print `video: ` ) ( nurl_print a ) ( nurl_print ` needs a value\n` )
            = bad 1
        } {
            ? ( __vc_streq a `--fps` ) {
                = fps ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = i0 + i0 1
            } {
                ? ( __vc_streq a `--out` ) {
                    = out ( nurl_argv + i0 1 ) = i0 + i0 1
                } {
                    ? | ( __vc_streq a `--quiet` ) ( __vc_streq a `-q` ) { = verbose 0 } {
                        ? == ( nurl_str_len file ) 0 { = file a } {
                            ( nurl_print `video: one file at a time (got ` )
                            ( nurl_print a ) ( nurl_print ` too)\n` )
                            = bad 1
                        }
                    }
                }
            }
        }
        = i0 + i0 1
    }
    ? != bad 0 { ^ 2 } {}
    ? == ( nurl_str_len file ) 0 {
        ( nurl_print `video: which file? — video frames walk.avi\n` )
        ^ 2
    } {}
    ? == 1 ( nurl_path_type file ) {} {
        ( nurl_print `video: no such file: ` ) ( nurl_print file ) ( nurl_print `\n` )
        ^ 1
    }
    : ~ String odir ( string_from out )
    ? == ( nurl_str_len out ) 0 {
        = odir ( vid_frames_dir file )
    } {}
    : ~ i rc 0
    ?? ( vid_extract file fps ( string_data odir ) verbose ) {
        T n → {
            ? != verbose 0 {
                ( nurl_print ( nurl_str_int n ) )
                ( nurl_print ` frames -> ` )
                ( nurl_print ( string_data odir ) ) ( nurl_print `\n` )
            } {}
            ? == n 0 {
                ( nurl_print `video: the file yielded no frames\n` )
                = rc 1
            } {}
        }
        F e → {
            ( nurl_print `video: ` ) ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            = rc 1
        }
    }
    ^ rc
}

// A rate as it is written, `25` or `24000/1001`: which part of it, 0 or 1; 0
// where there is no such number.
@ __vc_rate s text i part → i {
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i at 0
    ~ & < at n != 47 ( slice_byte t at ) { = at + at 1 }
    ? < at n {
        : i a ( __vc_whole ( slice_window [u] t 0 at ) )
        : i b ( __vc_whole ( slice_window [u] t + at 1 - - n at 1 ) )
        ^ ? | < a 1 < b 1 0 ? == part 0 a b
    } {}
    : i whole ( __vc_whole t )
    ? > whole 0 { ^ ? == part 0 whole 1 } {}
    : f x ?? ( float_parse_slice t ) { T v → v F _ → 0.0 }
    ? & > x 0.0005 < x 100000.0 {} { ^ 0 }
    // (23.976, 29.97, 59.94: what is meant is 24000/1001 and its like)
    : f up ( float_ceil x )
    ? & > - up x 0.01 < ( float_abs - x / * up 1000.0 1001.0 ) 0.005 { ^ ? == part 0 * 1000 # i up 1001 } {}
    ^ ? == part 0 # i ( float_round * x 1000.0 ) 1000
}

// A whole number of at most nine digits; 0 for anything else.
@ __vc_whole ( Slice u ) t → i {
    : i n ( slice_len [u] t )
    ? | == n 0 > n 9 { ^ 0 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ 0 } {}
        = v + * v 10 - c 48
        = k + k 1
    }
    ^ v
}

@ __vc_joined ! i VideoErr r s out → i {
    ^ ?? r {
        T n → {
            ( nurl_print ( nurl_str_int n ) )
            ( nurl_print ` frames -> ` ) ( nurl_print out ) ( nurl_print `\n` )
            0
        }
        F e → {
            ( __vc_line `video: ` ( vid_err_text e ) )
            1
        }
    }
}

@ __vc_join → i {
    : ( Vec String ) inputs ( vec_new [String] )
    : ~ s out ``
    : ~ s sound ``
    : ~ i fps 10
    : ~ i per 1
    : ~ i quality 90
    : ~ b film F
    : ~ VidFilmHow how ( vid_film_how )
    : i argc ( nurl_argc )
    : ~ i k 2
    ~ < k argc {
        : s a ( nurl_argv k )
        : b ours | | ( __vc_streq a `--crf` ) ( __vc_streq a `--audio` ) ( __vc_streq a `--kbps` )
        ? | | | ours ( __vc_streq a `--fps` ) ( __vc_streq a `--out` ) ( __vc_streq a `--quality` ) {
            ? >= + k 1 argc {
                ( nurl_print `video: ` ) ( nurl_print a ) ( nurl_print ` needs a value\n` )
                ^ 2
            } {}
            : s v ( nurl_argv + k 1 )
            ? ours { = film T } {}
            ? ( __vc_streq a `--out` ) { = out v } {}
            ? ( __vc_streq a `--fps` ) { = fps ( __vc_rate v 0 ) = per ( __vc_rate v 1 ) } {}
            ? ( __vc_streq a `--quality` ) { = quality ( nurl_str_to_int v ) } {}
            ? ( __vc_streq a `--crf` ) { = . how crf ( nurl_str_to_float v ) } {}
            ? ( __vc_streq a `--kbps` ) { = . how kbps ( nurl_str_to_int v ) } {}
            ? ( __vc_streq a `--audio` ) { = sound v } {}
            = k + k 2
        } {
            ?? ( vid_join_inputs a inputs ) {
                T _ → {}
                F e → { ( __vc_line `video: ` ( vid_err_text e ) ) ^ 1 }
            }
            = k + k 1
        }
    }
    ? | == 0 ( nurl_str_len out ) == 0 ( vec_len [String] inputs ) {
        ( nurl_print `video: join what, and where to? — video join frames/ --out clip.mp4 --fps 10\n` )
        ^ 2
    } {}
    ? | | | < fps 1 < per 1 < quality 1 > quality 100 {
        ( nurl_print `video: --fps is a number above 0 or a fraction (30000/1001), --quality 1 to 100\n` )
        ^ 2
    } {}
    ? film { ^ ( __vc_joined ( vid_join_film inputs out fps per how sound ) out ) } {}
    ? != per 1 { ( nurl_print `video: a fraction as --fps needs --crf\n` ) ^ 2 } {}
    ^ ( __vc_joined ( vid_join inputs out fps quality ) out )
}

@ __vc_line s label String text → v {
    ( nurl_print label )
    ( nurl_print ( string_data text ) )
    ( nurl_print `\n` )
}

// ticks as seconds with three decimals
@ __vc_seconds i ticks VidTimebase tb → String {
    : i ms ( vid_ts_rescale ticks tb @ VidTimebase { 1 1000 } )
    : String t ( string_new )
    ( string_push_int t / ms 1000 )
    ( string_push_str t `.` )
    : i frac % ms 1000
    ? < frac 100 { ( string_push_str t `0` ) } {}
    ? < frac 10 { ( string_push_str t `0` ) } {}
    ( string_push_int t frac )
    ^ t
}

@ __vc_stream i k VidStream f → v {
    : String t ( string_new )
    ( string_push_int t k )
    ( string_push_str t ?? . f kind { VidIsVideo → ` video ` VidIsAudio → ` audio ` VidIsOther → ` other ` } )
    ( string_push_str t ? == 0 ( string_len . f codec ) `unknown` ( string_data . f codec ) )
    ? > ( string_len . f tag ) 0 {
        ( string_push_str t ` (` )
        ( string_push_str t ( string_data . f tag ) )
        ( string_push_str t `)` )
    } {}
    ? > . f width 0 {
        ( string_push_str t ` ` )
        ( string_push_int t . f width )
        ( string_push_str t `x` )
        ( string_push_int t . f height )
    } {}
    ? > . f rate 0 {
        ( string_push_str t ` ` )
        ( string_push_int t . f rate )
        ( string_push_str t ` Hz, ` )
        ( string_push_int t . f channels )
        ( string_push_str t ? == . f channels 1 ` channel` ` channels` )
    } {}
    ? != . f rotation 0 {
        ( string_push_str t `, turned ` )
        ( string_push_int t * . f rotation 90 )
        ( string_push_str t ` degrees` )
    } {}
    ? . f mirror { ( string_push_str t `, mirrored` ) } {}
    ? . f cover { ( string_push_str t `, a still` ) } {}
    ? > . f duration 0 {
        ( string_push_str t `, ` )
        ( string_push_str t ( string_data ( __vc_seconds . f duration . f tb ) ) )
        ( string_push_str t ` s` )
    } {}
    ( __vc_line `stream     ` t )
}

@ __vc_probe → i {
    ? < ( nurl_argc ) 3 {
        ( nurl_print `video: which file? — video probe walk.avi\n` )
        ^ 2
    } {}
    : s file ( nurl_argv 2 )
    ?? ( vid_avi_open file ) {
        T av → {
            ( nurl_print `container  RIFF/AVI\n` )
            ( nurl_print `fps        ` )
            ( nurl_print ( nurl_str_int / ( vid_avi_fps_num av ) ( vid_avi_fps_den av ) ) )
            ( nurl_print ` (` ) ( nurl_print ( nurl_str_int ( vid_avi_fps_num av ) ) )
            ( nurl_print `/` ) ( nurl_print ( nurl_str_int ( vid_avi_fps_den av ) ) )
            ( nurl_print `)\n` )
            ( nurl_print `movi       ` ) ( nurl_print ( nurl_str_int ( vid_avi_movi_off av ) ) )
            ( nurl_print ` .. ` ) ( nurl_print ( nurl_str_int ( vid_avi_movi_end av ) ) )
            ( nurl_print `\n` )
        }
        F _ → { ?? ( __vc_container file ) { T _ → {} F _ → {} } }
    }
    ^ ?? ( __vc_streams file ) {
        T _ → 0
        F e → {
            ( __vc_line `video: ` ( vid_err_text e ) )
            1
        }
    }
}

@ __vc_container s file → !i VideoErr {
    : %VidDemuxer d \ ( vid_demux_open \ ( vid_source_file file ) )
    ( nurl_print `container  ` ) ( nurl_print ( vid_demux_name d ) ) ( nurl_print `\n` )
    ^ @ !i VideoErr { T 0 }
}

@ __vc_streams s file → !i VideoErr {
    : %VidDemuxer d \ ( vid_demux_open \ ( vid_source_file file ) )
    : ~ i k 0
    ~ < k ( vid_demux_streams d ) {
        ( __vc_stream k ( vid_demux_info d k ) )
        = k + k 1
    }
    ^ @ !i VideoErr { T k }
}

@ main → i {
    ? < ( nurl_argc ) 2 { ^ ( __vc_usage ) } {}
    : s cmd ( nurl_argv 1 )
    ? | ( __vc_streq cmd `--help` ) ( __vc_streq cmd `-h` ) { : i _u ( __vc_usage ) ^ 0 } {}
    ? ( __vc_streq cmd `--version` ) { ( __vc_version ) ^ 0 } {}
    ? ( __vc_streq cmd `frames` ) { ^ ( __vc_frames ) } {}
    ? ( __vc_streq cmd `probe` ) { ^ ( __vc_probe ) } {}
    ? ( __vc_streq cmd `join` ) { ^ ( __vc_join ) } {}
    // `video walk.avi` — the obvious spelling does the obvious thing:
    // treat a lone video-looking argument as `frames`.
    ? & == ( nurl_argc ) 2 ( vid_is_video cmd ) {
        // shift: __vc_frames reads from argv[2] on, but there is no room
        // to rewrite argv — simplest is to inline the default run
        ? == 1 ( nurl_path_type cmd ) {} {
            ( nurl_print `video: no such file: ` ) ( nurl_print cmd ) ( nurl_print `\n` )
            ^ 1
        }
        : String odir ( vid_frames_dir cmd )
        : ~ i rc 0
        ?? ( vid_extract cmd 10 ( string_data odir ) 1 ) {
            T n → {
                ( nurl_print ( nurl_str_int n ) )
                ( nurl_print ` frames -> ` )
                ( nurl_print ( string_data odir ) ) ( nurl_print `\n` )
                ? == n 0 { = rc 1 } {}
            }
            F e → {
                ( nurl_print `video: ` ) ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                = rc 1
            }
        }
        ^ rc
    } {}
    ( nurl_print `video: unknown command ` ) ( nurl_print cmd ) ( nurl_print `\n` )
    ^ ( __vc_usage )
}
