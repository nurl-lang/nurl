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
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/signal.nu`
$ `stdlib/core/posix.nu`
$ `deps/image/src/core.nu`
$ `deps/video/src/err.nu`
$ `deps/video/src/video.nu`
$ `src/keep.nu`
$ `src/v4l2.nu`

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

// Two pipes for a camera and a signal: which of them the wait is over for.
unsafe @ waits inout Tally t → v {
    : ( Vec u ) ends ( vec_zeroed [u] 8 )
    ? != 0 # i ( pipe ( vec_data [u] ends ) ) { ( check t F `a pipe` ) ^ } {}
    : i out ( nurl_peek_i32 ( vec_data [u] ends ) 0 )
    : i in ( nurl_peek_i32 ( vec_data [u] ends ) 1 )
    : i sig ( signal_constant `SIGINT` )
    : i _on ( signal_install sig \ i _s → v {} )
    : ( Vec u ) one ( vec_zeroed [u] 1 )
    ( check t == 1 ( write # i32 in ( vec_data [u] one ) 1 ) `(a frame is there)` )
    ( check t ( cam_wait_fds out -1 ) `a frame ends the wait` )
    ( check t ( cam_wait_fds out ( signal_pipe_fd ) ) `also where Ctrl-C could` )
    ( check t == 1 ( read # i32 out ( vec_data [u] one ) 1 ) `(it is taken)` )
    // now the camera stalls
    : !Thread ThreadErr later ( thread_spawn \ → v { ( sleep_ms 50 ) : i _r ( signal_raise ( signal_constant `SIGINT` ) ) } )
    ( check t ! ( cam_wait_fds out ( signal_pipe_fd ) ) `Ctrl-C ends it when no frame comes` )
    ( check t ( signal_pending sig ) `and is what ends the loop` )
    ?? later { T h → { : i _j ( thread_join h ) } F _ → { ( check t F `a thread` ) } }
    ( signal_clear sig )
    : i _a ( close # i32 out )
    : i _b ( close # i32 in )
}

// A camera's frame, whose size is the driver's word, is never read or
// written past its end.
@ converts inout Tally t → v {
    : ( Vec u ) grey ( vec_zeroed [u] 8 )
    : ~ i k 0
    ~ < k 8 { ( vec_put [u] grey k # u ? == 0 % k 2 235 128 ) = k + k 1 }  // white
    : ( Vec u ) rgb ( vec_zeroed [u] 12 )
    : ( Slice u ) src ( slice_from_vec [u] grey )
    : ( Slice u ) dst ( slice_from_vec [u] rgb )
    ( check t ! ( yuyv_rgb ( slice_prefix [u] src 7 ) 4 dst ) `a frame that is too short is refused` )
    ( check t ! ( yuyv_rgb src 4 ( slice_prefix [u] dst 11 ) ) `and one there is no room for` )
    ( check t ! ( yuyv_rgb src -4 dst ) `and one of no size` )
    ( check t ! ( yuyv_rgb src 3 dst ) `and half a pair` )
    ( check t ! ( yuyv_rgb src 4611686018427387904 dst ) `and one whose bytes wrap` )
    ( check t & == 0 # i ( vec_at [u] rgb 0 ) ( yuyv_rgb src 4 dst ) `a whole one is converted` )
    ( check t & == 255 # i ( vec_at [u] rgb 0 ) == 255 # i ( vec_at [u] rgb 11 ) `to the last pixel` )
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
    ( converts t )
    ? ( cam_here ) { ( waits t ) } { ( nurl_print `NOT RUN the wait for a camera: this system has no V4L2\n` ) }
    ( check t ?? ( keep_open `` 32 24 ) { T _ → T F _ → F } `without --out nothing is kept` )
    ^ ? == . t bad 0 0 1
}
