// packages/video/tests/cost.nu — decode a video and nothing else.
//
//   cost <file> [<times> [<threads>]]
//
// For the clock, and for cost_gate.sh, which counts instructions: what a
// second run through the file costs is decoding alone.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/time.nu`
$ `../src/err.nu`
$ `../src/source.nu`
$ `../src/frame.nu`
$ `../src/reader.nu`
$ `../src/video.nu`

@ decode s path i threads → !i VideoErr {
    : ~ VidReader r \ ( vid_reader \ ( vid_source_file path ) ( vid_codecs ) threads )
    : ~ i n 0
    : ~ b more T
    ~ more { ?? \ ( vid_next r ) { T _ → { = n + n 1 } F → { = more F } } }
    ^ @ !i VideoErr { T n }
}

@ main → i {
    ? < ( nurl_argc ) 2 { ( nurl_print `cost <file> [<times> [<threads>]]\n` ) ^ 2 } {}
    : i times ? > ( nurl_argc ) 2 ( nurl_str_to_int ( nurl_argv 2 ) ) 1
    : i threads ? > ( nurl_argc ) 3 ( nurl_str_to_int ( nurl_argv 3 ) ) 1
    : i t0 ( monotonic_ns )
    : ~ i frames 0
    : ~ i k 0
    ~ < k times {
        ?? ( decode ( nurl_argv 1 ) threads ) {
            T n → { = frames + frames n }
            F e → {
                : String m ( vid_err_text e )
                ( nurl_print ( string_data m ) ) ( nurl_print `\n` )
                ^ 1
            }
        }
        = k + k 1
    }
    ( nurl_print ( nurl_str_int frames ) ) ( nurl_print ` frames ` )
    ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_print ` ms\n` )
    ^ 0
}
