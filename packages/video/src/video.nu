// packages/video/src/video.nu — a video file, as frames.
//
// In memory (reader.nu, frame.nu, convert.nu):
//
//   ( vid_open path )               → !VidReader VideoErr
//   ( vid_info r )                  → VidStream   size, time, rotation …
//   ( vid_next r )                  → !?VidFrame VideoErr
//   ( vid_seek r pts )  ( vid_at r times )  ( vid_spread r n )
//   ( vid_frame_image f maxside )   → Image       upright, in RGB
//
// As JPEG files in a directory, numbered 000000.jpg on:
//
//   ( vid_extract path fps outdir verbose )   → !i String   frames kept
//   ( vid_extract_count path count maxside outdir fallback_fps verbose )
//                                             → !i String   frames kept
//   ( vid_duration_s path )      → f        seconds, -1.0 unknown
//   ( vid_is_video path )        → b        the extension is a video's
//   ( vid_frames_dir path )      → String   <dir>/<stem>_frames
//
// The AVI parser on its own:
//
//   ( vid_avi_open path )        → !VidAvi String
//   ( vid_avi_fps_num v ) ( vid_avi_fps_den v ) ( vid_avi_vstream v )
//   ( vid_avi_movi_off v ) ( vid_avi_movi_end v )  → i  stream metadata
//   ( vid_avi_extract v outdir stride ) → !i String
//   ( vid_avi_close v )          → v        early release (optional)
//
// What the package reads itself needs nothing installed. A file it cannot
// read is handed to `ffmpeg` by the calls that write files, when it is on
// PATH; when it is not, the error says what the file is and what to install.
// A VidAvi and a VidReader release themselves.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/float.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/image.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `demux.nu`
$ `avi.nu`
$ `frame.nu`
$ `decode.nu`
$ `mjpeg.nu`
$ `h264.nu`
$ `reader.nu`
$ `convert.nu`

// ── in memory ───────────────────────────────────────────────────────

// Every codec the package has. A program that wants fewer lists its own and
// calls vid_reader.
@ vid_codecs → VidCodecs {
    : ~ VidCodecs c ( vid_codecs_new )
    ( vid_codecs_add c ( vid_mjpeg_codec ) )
    ( vid_codecs_add c ( vid_h264_codec ) )
    ^ c
}

// The first moving picture of the file at `path`.
@ vid_open s path → !VidReader VideoErr {
    : %VidSource src \ ( vid_source_file path )
    ^ ( vid_reader src ( vid_codecs ) ( sys_cpu_count ) )
}

// ── what is a video ─────────────────────────────────────────────────

@ __vd_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

@ __vd_ext_is s name s ext → b {
    : ( Slice u ) name_b ( slice_of_str name )
    : i n ( slice_len [u] name_b )
    : ( Slice u ) ext_b ( slice_of_str ext )
    : i m ( slice_len [u] ext_b )
    ? <= n m { ^ F } {}
    : ~ i k 0
    ~ < k m {
        ? != ( __vd_lower ( slice_byte name_b + - n m k ) ) ( slice_byte ext_b k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A positional argument with one of these extensions is a video, the
// way a directory is a frames directory.
@ vid_is_video s path → b {
    ? ( __vd_ext_is path `.avi` ) { ^ T } {}
    ? ( __vd_ext_is path `.mp4` ) { ^ T } {}
    ? ( __vd_ext_is path `.mov` ) { ^ T } {}
    ? ( __vd_ext_is path `.mkv` ) { ^ T } {}
    ? ( __vd_ext_is path `.m4v` ) { ^ T } {}
    ? ( __vd_ext_is path `.webm` ) { ^ T } {}
    ^ F
}

// `<dir>/<stem>_frames` — the conventional place: next to the video,
// named after it, so what a run leaves behind is self-explaining.
@ vid_frames_dir s path → String {
    : String d ( path_dirname path )
    : String base ( path_basename path )
    // strip the extension: everything from the last '.' on
    : s bd ( string_data base )
    : ( Slice u ) bd_b ( slice_of_str bd )
    : i bl ( slice_len [u] bd_b )
    : ~ i dot bl
    : ~ i k 0
    ~ < k bl {
        ? == ( slice_byte bd_b k ) 46 { = dot k } {}
        = k + k 1
    }
    : String stem ( string_new )
    = k 0
    ~ < k dot { ( string_push_char stem ( slice_byte bd_b k ) ) = k + k 1 }
    ( string_push_str stem `_frames` )
    : String out ( path_join ( string_data d ) ( string_data stem ) )
    ^ out
}

// ── the AVI parser on its own ───────────────────────────────────────

: VidAviImpl { VidAviFile avi i stream }

// An opened AVI is a handle on its state in a Locked (stdlib/std/thread.nu):
// every copy is the same open file and the last owner closes it.
: VidAvi { ( Locked VidAviImpl ) st }

@ VidAvi_share VidAvi h → VidAvi { ^ @ VidAvi { ( Locked_share [VidAviImpl] . h st ) } }

@ VidAvi_drop sink VidAvi h → v {}

@ vid_avi_open s path → !VidAvi String {
    ?? ( __vd_avi_open path ) {
        T v → { ^ @ !VidAvi String { T v } }
        F e → { ^ @ !VidAvi String { F ( vid_err_text e ) } }
    }
}

@ __vd_avi_open s path → !VidAvi VideoErr {
    : %VidSource src \ ( vid_source_file path )
    : VidAviFile a \ ( vid_avi_parse src )
    : ~ i k 0
    ~ < k ( vid_demux_streams a ) {
        : VidStream f ( vid_demux_info a k )
        ?? . f kind {
            VidIsVideo → { ^ @ !VidAvi VideoErr { T @ VidAvi { ( locked_new [VidAviImpl] @ VidAviImpl { a k } ) } } }
            _ → {}
        }
        = k + k 1
    }
    ^ @ !VidAvi VideoErr { F ( vid_err_damaged `no video stream found in the AVI` ) }
}

@ __vd_timebase VidAvi h → VidTimebase {
    ^ ( locked_apply [VidAviImpl VidTimebase] . h st \ inout VidAviImpl v → VidTimebase { ^ . ( vid_demux_info . v avi . v stream ) tb } )
}

// The stream's declared frame rate, fps_num / fps_den in lowest terms.
@ vid_avi_fps_num VidAvi h → i { ^ . ( __vd_timebase h ) den }

@ vid_avi_fps_den VidAvi h → i { ^ . ( __vd_timebase h ) num }

// Index of the video stream (the NN of its 'NNdc' chunks).
@ vid_avi_vstream VidAvi h → i { ^ ( locked_apply [VidAviImpl i] . h st \ inout VidAviImpl v → i { ^ . v stream } ) }

// The first movi list's payload: [movi_off, movi_end) in the file.
@ vid_avi_movi_off VidAvi h → i { ^ ( locked_apply [VidAviImpl i] . h st \ inout VidAviImpl v → i { ^ . ( vec_at [VidAviSpan] . . v avi movi 0 ) off } ) }

@ vid_avi_movi_end VidAvi h → i { ^ ( locked_apply [VidAviImpl i] . h st \ inout VidAviImpl v → i { ^ . ( vec_at [VidAviSpan] . . v avi movi 0 ) end } ) }

// Let go of `v` now rather than at the end of its owner's scope; the last
// owner's drop closes the file.
@ vid_avi_close sink VidAvi v → v {}

@ __vd_frame_path s outdir i n → String {
    : String digits ( string_new )
    ( string_push_int digits n )
    : String name ( string_new )
    : ~ i pad ( string_len digits )
    ~ < pad 6 { ( string_push_char name 48 ) = pad + pad 1 }
    ( string_push_str name ( string_data digits ) )
    ( string_push_str name `.jpg` )
    ^ ( path_join outdir ( string_data name ) )
}

@ __vd_write s path ( Vec u ) bytes → !v String {
    ?? ( write_file_bytes path bytes ) {
        T _ → { ^ @ !v String { T 0 } }
        F _ → {
            : String m ( string_from `cannot write ` )
            ( string_push_str m path )
            ^ @ !v String { F m }
        }
    }
}

// Write every `stride`-th video packet, a whole JPEG each, to `outdir` as
// it is: nothing is decoded and nothing lost. Returns the kept count.
@ vid_avi_extract VidAvi h s outdir i stride → !i String {
    : ~ VidAviImpl v ( locked_take [VidAviImpl] . h st )
    : !i String r ( __vd_avi_copy v outdir ? < stride 1 1 stride )
    ( locked_restore [VidAviImpl] . h st v )
    ^ r
}

@ __vd_avi_copy inout VidAviImpl v s outdir i stride → !i String {
    : i k . v stream
    : VidPlace start ( vid_demux_tell . v avi k )
    : ~ i seen 0
    : ~ i kept 0
    : ~ b more T
    : ~ ? String bad @ ?String { F }
    ~ more {
        ?? ( vid_demux_next . v avi k ) {
            F e → { = bad @ ?String { T ( vid_err_text e ) } = more F }
            T got → {
                ?? got {
                    F → { = more F }
                    T p → {
                        ? == 0 % seen stride {
                            ?? ( __vd_copy_one . v avi p ( string_data ( __vd_frame_path outdir kept ) ) ) {
                                T _ → { = kept + kept 1 }
                                F e → { = bad @ ?String { T e } = more F }
                            }
                        } {}
                        = seen + seen 1
                    }
                }
            }
        }
    }
    ( vid_demux_go . v avi k start )
    ?? bad { T e → { ^ @ !i String { F e } } F → {} }
    ^ @ !i String { T kept }
}

@ __vd_copy_one inout VidAviFile a VidPacket p s path → !v String {
    ?? ( vid_demux_read a p ) {
        F e → { ^ @ !v String { F ( vid_err_text e ) } }
        T bytes → {
            ? | | < ( vec_len [u] bytes ) 2 != # i ( vec_at [u] bytes 0 ) 255 != # i ( vec_at [u] bytes 1 ) 216 {
                ^ @ !v String { F ( string_from `the AVI's video chunks are not JPEG (fccHandler is not MJPG) — re-encode, or install ffmpeg` ) }
            } {}
            ^ ( __vd_write path bytes )
        }
    }
}

// ── ffmpeg (what the package cannot decode) ─────────────────────────

@ __vd_ffmpeg s path s outdir i fps s why → !i String {
    : String vf ( string_from `fps=` )
    ( string_push_int vf fps )
    ^ ( __vd_ffmpeg_vf path outdir ( string_data vf ) `` why )
}

// ffmpeg with a whole -vf filter chain of the caller's. `map` names the
// input stream to decode (e.g. `0:v:0`); `` keeps ffmpeg's own choice. `why`
// is what kept the package from reading the file.
@ __vd_ffmpeg_vf s path s outdir s vf s map s why → !i String {
    : String pat ( path_join outdir `%06d.jpg` )
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args `-hide_banner` ) ( vec_push [s] args `-loglevel` )
    ( vec_push [s] args `error` ) ( vec_push [s] args `-y` )
    ( vec_push [s] args `-i` ) ( vec_push [s] args path )
    ? > ( nurl_str_len map ) 0 { ( vec_push [s] args `-map` ) ( vec_push [s] args map ) } {}
    ( vec_push [s] args `-vf` ) ( vec_push [s] args vf )
    // frames out as they come, never padded to a constant rate
    ( vec_push [s] args `-vsync` ) ( vec_push [s] args `vfr` )
    ( vec_push [s] args `-qscale:v` ) ( vec_push [s] args `2` )
    ( vec_push [s] args `-start_number` ) ( vec_push [s] args `0` )
    ( vec_push [s] args ( string_data pat ) )
    : ~ i rc -1
    : ~ String err ( string_new )
    ?? ( process_run `ffmpeg` args `` ) {
        T o → {
            = rc ( output_exit_code o )
            ? != rc 0 {
                ( string_push_str err `ffmpeg failed:\n` )
                ( string_push_str err ( output_stderr o ) )
            } {}
        }
        F _e → {
            ( string_push_str err why )
            ( string_push_str err `.\nThis file needs ffmpeg, and ffmpeg is not on PATH (apt install ffmpeg).` )
        }
    }
    ? != rc 0 { ^ @ !i String { F err } } {}
    // count what landed
    : ~ i n 0
    ?? ( dir_list outdir ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → { ? ( __vd_ext_is ( string_data nm ) `.jpg` ) { = n + n 1 } {} }
                    F → {}
                }
                = k + k 1
            }
        }
        F _e → {}
    }
    ^ @ !i String { T n }
}

// ── the front door ──────────────────────────────────────────────────

// Remove a previous extraction's frames so a shorter run cannot inherit
// a longer one's tail. Only the files this module itself writes —
// six digits and .jpg/.png — nothing else in the directory is touched.
@ __vd_clean s outdir → v {
    ?? ( dir_list outdir ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → {
                        : s nd ( string_data nm )
                        : ( Slice u ) nd_b ( slice_of_str nd )
                        : i nl ( slice_len [u] nd_b )
                        : b frame | ( __vd_ext_is nd `.jpg` ) ( __vd_ext_is nd `.png` )
                        ? & frame == nl 10 {
                            : ~ b digits T
                            : ~ i d 0
                            ~ < d 6 {
                                : i c ( slice_byte nd_b d )
                                ? | < c 48 > c 57 { = digits F } {}
                                = d + d 1
                            }
                            ? digits {
                                : String fp ( path_join outdir nd )
                                : i32 _u ( unlink ( string_data fp ) )
                            } {}
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _e → {}
    }
}

@ __vd_prepare s outdir → !v String {
    ?? ( dir_create_all outdir ) {
        T _ → {
            ( __vd_clean outdir )
            ^ @ !v String { T 0 }
        }
        F _ → {
            : String m ( string_from `cannot create ` )
            ( string_push_str m outdir )
            ^ @ !v String { F m }
        }
    }
}

// What the reader hands out, as JPEG files. A video whose end is damaged
// gives the frames before it.
@ __vd_drain inout VidReader r i maxside s outdir → !i String {
    : ~ i n 0
    ~ T {
        ?? ( vid_next r ) {
            F e → { ^ @ !i String { F ( vid_err_text e ) } }
            T got → {
                ?? got {
                    F → {
                        ? == n 0 {
                            : s why ( vid_trouble r )
                            ^ @ !i String { F ( string_from ? == ( nurl_str_len why ) 0 `the video has no frames` why ) }
                        } {}
                        ^ @ !i String { T n }
                    }
                    T f → {
                        : i _w \ ( __vd_write_i ( string_data ( __vd_frame_path outdir n ) ) ( jpeg_encode ( vid_frame_image f maxside ) 95 ) )
                        = n + n 1
                    }
                }
            }
        }
    }
    ^ @ !i String { T n }
}

@ __vd_write_i s path ( Vec u ) bytes → !i String {
    ?? ( __vd_write path bytes ) { T _ → { ^ @ !i String { T 0 } } F e → { ^ @ !i String { F e } } }
}

// Extract `path` at ~`fps` frames per second into `outdir`. Returns how many
// frames; the caller feeds the directory to the ordinary frames pipeline.
// `verbose` gates the progress line. MJPEG in AVI keeps every
// round(its rate / fps)-th frame, each JPEG as it was recorded; any other
// video gives the frame on screen every 1 / fps seconds, or every frame
// where it has fewer.
@ vid_extract s path i fps s outdir i verbose → !i String {
    ?? ( __vd_prepare outdir ) { T _ → {} F e → { ^ @ !i String { F e } } }
    : i want ? < fps 1 1 fps
    ?? ( __vd_avi_open path ) {
        T av → {
            : i num ( vid_avi_fps_num av )
            : i den ( vid_avi_fps_den av )
            : ~ i stride / + * 2 num * want den * 2 * want den
            ? < stride 1 { = stride 1 } {}
            ? != verbose 0 {
                ( nurl_print `video   ` ) ( nurl_print path )
                ( nurl_print `  ` ) ( nurl_print ( nurl_str_int / num den ) )
                ( nurl_print ` fps -> every ` )
                ( nurl_print ( nurl_str_int stride ) )
                ( nurl_print `. frame (MJPEG, copied as recorded)\n` )
            } {}
            ? ( __vd_is_mjpeg av ) { ^ ( vid_avi_extract av outdir stride ) } {}
        }
        F _ → {}
    }
    ?? ( vid_open path ) {
        T from → {
            : ~ VidReader r from
            ?? ( vid_rate r want 1 ) { T _ → {} F e → { ^ @ !i String { F ( vid_err_text e ) } } }
            ?? ( __vd_drain r 0 outdir ) {
                T n → {
                    ? != verbose 0 {
                        ( nurl_print `video   ` ) ( nurl_print path )
                        ( nurl_print ` -> ` ) ( nurl_print ( nurl_str_int n ) )
                        ( nurl_print ` frames, ` ) ( nurl_print ( nurl_str_int want ) )
                        ( nurl_print ` a second at most\n` )
                    } {}
                    ^ @ !i String { T n }
                }
                F why → { ^ ( __vd_ffmpeg_for path outdir want ( string_data why ) verbose ) }
            }
        }
        F e → {
            : String why ( vid_err_text e )
            ^ ( __vd_ffmpeg_for path outdir want ( string_data why ) verbose )
        }
    }
}

@ __vd_ffmpeg_for s path s outdir i fps s why i verbose → !i String {
    ( __vd_say_ffmpeg path why verbose )
    ^ ( __vd_ffmpeg path outdir fps why )
}

@ __vd_say_ffmpeg s path s why i verbose → v {
    ? == verbose 0 { ^ } {}
    ( nurl_print `video   ` ) ( nurl_print path )
    ( nurl_print `: ` ) ( nurl_print why )
    ( nurl_print ` -> ffmpeg\n` )
}

@ __vd_is_mjpeg VidAvi h → b {
    ^ ( locked_apply [VidAviImpl b] . h st \ inout VidAviImpl v → b { ^ != 0 ( nurl_str_eq ( string_data . ( vid_demux_info . v avi . v stream ) codec ) `mjpeg` ) } )
}

// ── a number of frames across the whole video ───────────────────────
//
// A frame rate is the wrong knob for a long video: two frames a second
// of a ten-minute walk is 1200 frames, and a cap on that keeps the first
// few seconds. What a reconstruction wants is N frames spread over ALL of
// it, so this asks for exactly that: the duration cut into N equal parts,
// the first frame of each kept — one frame every 25 s works as well as ten
// a second, and no frame is ever repeated.

// One ffprobe number (a duration in seconds), or -1.0.
@ __vd_probe_secs s path s stream s what → f {
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args `-v` ) ( vec_push [s] args `error` )
    ? > ( nurl_str_len stream ) 0 { ( vec_push [s] args `-select_streams` ) ( vec_push [s] args stream ) } {}
    ( vec_push [s] args `-show_entries` ) ( vec_push [s] args what )
    ( vec_push [s] args `-of` ) ( vec_push [s] args `default=nw=1:nk=1` )
    ( vec_push [s] args path )
    ?? ( process_run `ffprobe` args `` ) {
        T o → {
            ? == 0 ( output_exit_code o ) {
                : String raw ( string_from ( output_stdout o ) )
                : String t ( string_trim raw )
                // "N/A" and an empty answer both read as no number
                ? > ( string_len t ) 0 {
                    : f d ( nurl_str_to_float ( string_data t ) )
                    ? > d 0.0 { ^ d } {}
                } {}
            } {}
        }
        F _e → {}
    }
    ^ -1.0
}

// The duration of the video in seconds per ffprobe: the first MOVING video
// stream's own (the one vid_extract_count decodes — a container's duration
// can be a longer audio track's), else the container's when the stream
// does not say (often so in MKV); -1.0 when neither can be told.
@ vid_duration_s s path → f {
    : f v ( __vd_probe_secs path `V:0` `stream=duration` )
    ? > v 0.0 { ^ v } {}
    ^ ( __vd_probe_secs path `` `format=duration` )
}

// About `count` frames spread evenly over the whole of `path`, written to
// `outdir` as 000000.jpg on, the long side scaled down to at most
// `maxside` pixels (0 keeps the size). A video neither the package nor
// ffprobe can tell the duration of falls back to vid_extract at
// `fallback_fps`. No frame is ever written twice: a short video with fewer
// frames than `count` gives each of its frames once. Returns the number of
// frames written.
@ vid_extract_count s path i count i maxside s outdir i fallback_fps i verbose → !i String {
    ? <= count 0 { ^ ( vid_extract path fallback_fps outdir verbose ) } {}
    ?? ( vid_open path ) {
        T r → {
            ?? ( __vd_spread r path count maxside outdir verbose ) {
                T n → { ^ @ !i String { T n } }
                // such as a kind of JPEG that is not decoded here
                F why → { ^ ( __vd_ffmpeg_count path count maxside outdir fallback_fps verbose ( string_data why ) ) }
            }
        }
        F e → {
            : String why ( vid_err_text e )
            ^ ( __vd_ffmpeg_count path count maxside outdir fallback_fps verbose ( string_data why ) )
        }
    }
}

@ __vd_ffmpeg_count s path i count i maxside s outdir i fallback_fps i verbose s why → !i String {
    : f dur ( vid_duration_s path )
    ? <= dur 0.0 { ^ ( vid_extract path fallback_fps outdir verbose ) } {}
    ( __vd_say_ffmpeg path why verbose )
    ?? ( __vd_prepare outdir ) { T _ → {} F e → { ^ @ !i String { F e } } }
    // The video split into `count` equal bins of dur/count seconds; the
    // first frame to land in each bin is kept. A select filter rather than
    // the fps filter: fps makes up its rate by repeating frames, so a clip
    // with fewer frames than bins, a stream whose rate ffprobe cannot tell
    // or one whose rate varies came back as copies — here a bin with no
    // frame in it simply yields none, and nothing is ever repeated.
    : f step / dur # f count
    : String st ( string_from ( nurl_str_float step ) )
    : String vf ( string_new )
    ( string_push_str vf `select='isnan(prev_selected_t)+gt(floor(t/` )
    ( string_push_str vf ( string_data st ) )
    ( string_push_str vf `),floor(prev_selected_t/` )
    ( string_push_str vf ( string_data st ) )
    ( string_push_str vf `))'` )
    ? > maxside 0 {
        // the long side down to maxside, the other kept even (-2)
        ( string_push_str vf `,scale='if(gte(iw,ih),min(iw,` )
        ( string_push_int vf maxside )
        ( string_push_str vf `),-2)':'if(gte(iw,ih),-2,min(ih,` )
        ( string_push_int vf maxside )
        ( string_push_str vf `))'` )
    } {}
    // 0:V:0 — the first MOVING video stream: never an attached picture
    // (cover art), and the same stream whatever else the file carries
    : !i String got ( __vd_ffmpeg_vf path outdir ( string_data vf ) `0:V:0` why )
    ? != verbose 0 {
        ?? got {
            T n → {
                ( nurl_print `video   ` ) ( nurl_print path )
                ( nurl_print `  ` ) ( nurl_print ( nurl_str_int # i dur ) )
                ? < n count {
                    ( nurl_print ` s -> every frame there is (` )
                    ( nurl_print ( nurl_str_int n ) )
                    ( nurl_print ` of the ` ) ( nurl_print ( nurl_str_int count ) )
                    ( nurl_print ` asked for) (ffmpeg)\n` )
                } {
                    ( nurl_print ` s -> ` ) ( nurl_print ( nurl_str_int n ) )
                    ( nurl_print ` frames, one every ` )
                    ( nurl_print ( nurl_str_float / ( float_round * 10.0 step ) 10.0 ) )
                    ( nurl_print ` s (ffmpeg)\n` )
                }
            }
            F _e → {}
        }
    } {}
    ^ got
}

@ __vd_spread sink VidReader from s path i count i maxside s outdir i verbose → !i String {
    : ~ VidReader r from
    ?? ( __vd_prepare outdir ) { T _ → {} F e → { ^ @ !i String { F e } } }
    ?? ( vid_spread r count ) { T _ → {} F e → { ^ @ !i String { F ( vid_err_text e ) } } }
    : i n \ ( __vd_drain r maxside outdir )
    ? != verbose 0 {
        ( nurl_print `video   ` ) ( nurl_print path )
        ( nurl_print ` -> ` ) ( nurl_print ( nurl_str_int n ) )
        ( nurl_print ? < n count ` frames, every one there is\n` ` frames spread over all of it\n` )
    } {}
    ^ @ !i String { T n }
}
