// packages/yoloe/tests/keep_test.nu — what `yoloe cam --out` writes, without a
// camera or a GPU.
//
//   ../../nurl.sh tests/keep_test.nu /tmp/keep_test && /tmp/keep_test /tmp/kept
//
// (from the package directory; exits 0 when all hold)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `deps/image/src/core.nu`
$ `deps/video/src/err.nu`
$ `deps/video/src/video.nu`
$ `src/keep.nu`

: Tally { i bad }

@ check inout Tally t b right s what → v {
    ( nurl_print ? right `PASS ` `FAIL ` ) ( nurl_print what ) ( nurl_print `\n` )
    ? ! right { = . t bad + . t bad 1 } {}
}

// Three frames, seen at 0, 40 and 200 ms.
@ three inout Tally t s path → v {
    ?? ( keep_open path 32 24 ) {
        F why → { ( check t F ( string_data why ) ) }
        T k0 → {
            : ~ % Keep k k0
            : ( Vec i ) seen ( vec_new [i] )
            ( vec_push [i] seen 0 ) ( vec_push [i] seen 40 ) ( vec_push [i] seen 200 )
            : ~ i n 0
            ~ < n 3 {
                ( check t ?? ( keep_frame k ( image_new 32 24 3 ) n ( vec_at [i] seen n ) ) { T _ → T F _ → F } `a frame is kept` )
                = n + n 1
            }
            ( check t ?? ( keep_done k ) { T _ → T F _ → F } `and the last of them` )
        }
    }
}

@ times inout Tally t s path → v {
    ?? ( vid_open path ) {
        F e → { : String m ( vid_err_text e ) ( check t F ( string_data m ) ) }
        T r0 → {
            : ~ VidReader r r0
            : ( Vec i ) want ( vec_new [i] )
            ( vec_push [i] want 0 ) ( vec_push [i] want 40 ) ( vec_push [i] want 200 )
            : ~ i n 0
            : ~ b right T
            : ~ b more T
            ~ more {
                ?? ( vid_next r ) {
                    F _ → { = more F = right F }
                    T got → {
                        ?? got {
                            F → { = more F }
                            T f → {
                                ? | >= n 3 != / ( vid_frame_ns f ) 1000000 ? < n 3 ( vec_at [i] want n ) -1 { = right F } {}
                                = n + n 1
                            }
                        }
                    }
                }
            }
            ( check t & right == n 3 `the video shows each frame when it was seen` )
        }
    }
}

@ main → i {
    : s dir ( nurl_argv 1 )
    : ~ Tally t @ Tally { 0 }
    ?? ( dir_create_all dir ) { T _ → {} F _ → {} }
    : String clip ( path_join dir `seg.mp4` )
    ( three t ( string_data clip ) )
    ( times t ( string_data clip ) )
    : String frames ( path_join dir `frames` )
    ( three t ( string_data frames ) )
    : String third ( path_join ( string_data frames ) `frame00002.ppm` )
    ( check t ( file_exists ( string_data third ) ) `or lies in the directory, by number` )
    : String avi ( path_join dir `seg.avi` )
    ( check t ?? ( keep_open ( string_data avi ) 32 24 ) { T _ → F F _ → T } `AVI has no times of its own and is refused` )
    : String capitals ( path_join dir `SEG.AVI` )
    ( check t ?? ( keep_open ( string_data capitals ) 32 24 ) { T _ → F F _ → T } `in capitals too` )
    ( check t ?? ( keep_open `` 32 24 ) { T _ → T F _ → F } `without --out nothing is kept` )
    ^ ? == . t bad 0 0 1
}
