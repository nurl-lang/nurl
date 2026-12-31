// tests/lifecheck.nu — what the device still uses is not freed, whatever a
// program lets go of and when: buffers, kernels, tables and page-locked memory
// under graphs, launches and copies that nobody has waited for. It means most
// on the stand-in for the CUDA driver (tests/stand_in_test.sh), which is late
// on purpose and ends the program at the first use of memory that is gone.
//   lifecheck        → "life|ok …", SKIP with no device
//   LIFE_COPY=n      → the same with an asynchronous copy the driver refuses
//                      (CUDA_SIM_FAIL_COPY says which), of which n transfers
//                      or uploads that are waited for tell
//   LIFE_BREAK=n     → a device that fails under a launch (1; 4: a
//                      graph; CUDA_SIM_BREAK=life_break) or after a refused copy (2: a transfer's, 3: an
//                      upload's; CUDA_SIM_BREAK=copy): nobody can wait for its
//                      work any more, so nothing the work has may go
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/ext/env.nu`
$ `src/dev.nu`

: ~ i g_bad 0
: ~ i g_n 0

@ expect b ok s what → v {
    = g_n + g_n 1
    ? ok {} {
        = g_bad + g_bad 1
        ( nurl_print `FAIL ` ) ( nurl_print what ) ( nurl_print `\n` )
    }
}

@ all_are GpuKit kit GkBuf b i want → b {
    : ( Vec i ) got ( vec_zeroed [i] ( gk_buf_len b ) )
    ? ( gk_dbuf_download_i kit b got ) {} { ^ F }
    : ~ i j 0
    ~ < j ( vec_len [i] got ) { ? != ( vec_at [i] got j ) want { ^ F } {} = j + j 1 }
    ^ T
}

@ filled GpuKit kit i n i x → GkBuf {
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    : ( Vec i ) v ( vec_zeroed [i] n )
    : ~ i j 0
    ~ < j n { ( vec_put [i] v j x ) = j + j 1 }
    ( expect ( gk_dbuf_upload_i kit b v ) `fill a buffer` )
    ^ b
}

// y ← x + a, by a kernel.
@ add GpuKit kit GkBuf x GkBuf y i a → b { ^ ( add_as kit `life_add` x y a ) }

@ add_as GpuKit kit s name GkBuf x GkBuf y i a → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_i64 c `a` a )
    ^ ( gk_run_checked_dev kit c name `ST(y, gid, LD(x, gid) + a);` ( gk_grid ( gk_buf_len y ) 64 ) 64 )
}

@ one GkBuf b GpuPinned h → ( Vec GkPinCopy ) {
    : ( Vec GkPinCopy ) v ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] v @ GkPinCopy { ( mem_dup b ) ( gpu_pinned_share h ) 0 } )
    ^ v
}

@ none → ( Vec GkPinCopy ) { ^ ( vec_new [GkPinCopy] ) }

// A graph over buffers, a kernel, page-locked memory and pieces that all end
// with this call: it is left to run on what it holds.
@ orphan_graph Gpu g i n GpuPinned out → GpuGraph {
    : GpuKit kit ( gk_open 0 )
    ( gk_async kit T )
    : GkBuf x ( filled kit n 5 )
    : GkBuf y ( filled kit n 0 )
    : GkBuf z ( gk_pinned_buf kit out 0 n GK_I64 )
    : GkPieces t ( gk_pieces kit 2 4096 )
    : GpuPinned piece ( gk_pinned kit 4096 )
    ( expect ( gk_pieces_put t 0 piece ) `a piece` )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_pieces_in c `t` t ) ( gk_call_dev c `y` y )
    : GkLaunch l ( gk_record_dev kit c `life_pieces` `ST(y, gid, LD(y, gid) + (long long)LD32(t, gid * 4));` ( gk_grid 64 64 ) 64 )
    ( expect ( gk_launch_ok l ) `record a launch over pieces` )
    ( expect ( gpu_graph_begin g ) `begin a capture` )
    // (an upload of many buffers meanwhile is no part of it)
    : GkBuf w ( gk_dbuf_new kit n GK_I64 )
    : ( Vec i ) threes ( vec_zeroed [i] n )
    : ( Vec GkBuf ) to ( vec_new [GkBuf] )
    ( vec_push [GkBuf] to ( mem_dup w ) )
    : ( Vec ( Slice u ) ) from ( vec_new [( Slice u )] )
    ( vec_push [( Slice u )] from ( gpu_bytes_i ( slice_from_vec [i] threes ) ) )
    ( expect ( gk_dbuf_upload_batch kit to from T ) `a batch of uploads during a capture` )
    ( expect ( gk_sync kit ) `a wait during a capture` )
    ( gk_autosync F )
    : b ok & & ( add kit x y 2 ) ( add kit y z 1 ) ( gk_replay l )
    ( gk_autosync T )
    ( expect ok `launches into the graph` )
    : GpuGraph gr ( gpu_graph_end g )
    ( expect ( gpu_graph_ok gr ) `end the capture` )
    // (blocks a pool would hand out are given back to the driver as well)
    ( gk_pool F )
    ^ gr
}

@ graphs → v {
    : Gpu g ( gpu_open 0 )
    : i n 4096
    : GpuPinned out ( gpu_pinned g * 8 n )
    : GpuGraph gr ( orphan_graph g n ( gpu_pinned_share out ) )
    ( gk_pool T )
    : ~ i r 0
    ~ < r 3 {
        ( gpu_pinned_put_i64 out * 8 - n 1 0 )
        ( expect == 0 ( gpu_graph_start g gr ) `start a graph whose buffers, kernels and kit are gone` )
        ( expect ( gpu_graph_wait g ) `it ran` )
        ( expect == 8 ( gpu_pinned_i64 out * 8 - n 1 ) `its answer` )
        = r + r 1
    }
    // … and it may go while it runs
    ( expect == 0 ( gpu_graph_start g gr ) `start it once more` )
    ( gpu_graph_free gr )
}

// A kernel that nobody waited for reads and writes page-locked memory whose
// owners all go.
@ launches GpuKit kit → v {
    ( gk_async kit T )
    : i n 4096
    : ~ i r 0
    ~ < r 10 {
        : GpuPinned h ( gk_pinned kit * 16 n )
        : GkBuf a ( gk_pinned_buf kit h 0 n GK_I64 )
        : GkBuf b ( gk_pinned_buf kit h * 8 n n GK_I64 )
        ( expect ( add kit a b 1 ) `a launch over page-locked memory` )
        = r + r 1
    }
    ( gk_async kit F )
    ( expect ( gk_sync kit ) `sync` )
}

// One device that is not there does not change what the process computes on.
@ no_such_device GpuKit kit → v {
    : GkBuf b ( filled kit 64 7 )
    : b cpu ( gpu_is_cpu )
    : GpuKit k9 ( gk_open 99 )
    ( expect == cpu ( gpu_is_cpu ) `the backend is the one it was` )
    ? cpu {} { ( expect ! ( gk_ok k9 ) `a device that is not there, beside one that is` ) }
    ( expect ( all_are kit b 7 ) `a buffer of the first device after that` )
    // what is asked of it is asked of no device, not of the one bound last
    ? cpu {} {
        : Gpu g ( gk_gpu kit )
        : Gpu bad ( gpu_open 99 )
        ( expect ( gpu_graph_begin g ) `begin a capture` )
        ( expect ! ( gpu_graph_ok ( gpu_graph_end bad ) ) `no graph from the device that is not there` )
        ( expect ( gpu_recording g ) `the capture is still open` )
        : GpuGraph _e ( gpu_graph_end g )
        ( expect ! ( gpu_timer_ok ( gpu_timer_new bad ) ) `nor a timer` )
        ( expect & == 0 ( gpu_mem_free bad ) == 0 ( gpu_mem_total bad ) `nor memory` )
        ( expect != 0 ( gpu_sync bad ) `nor anything to wait for` )
    }
}

// Threads launching at once, each with its own arguments.
@ side_by_side → v {
    : ( Channel i ) done ( chan_new [i] )
    : ~ i t 0
    ~ < t 4 {
        : ( Channel i ) d ( Channel_share [i] done )
        : i mine t
        ?? ( thread_spawn_owned \ → v { ( chan_send [i] d ( launch_many mine ) ) } ) { T th → { ( thread_detach th ) } F _ → { ( chan_send [i] done 1 ) } }
        = t + t 1
    }
    : ~ i bad 0
    = t 0
    ~ < t 4 { = bad + bad ?? ( chan_recv [i] done ) { T x → x F → 1 } = t + t 1 }
    ( expect == bad 0 `each thread's launches got its own arguments` )
}

@ launch_many i t → i {
    : GpuKit kit ( gk_open 0 )
    : GkBuf x ( gk_dbuf_new kit 64 GK_I64 )
    : GkBuf y ( gk_dbuf_new kit 64 GK_I64 )
    : ~ i bad ? ( gk_dbuf_upload_i kit x ( vec_zeroed [i] 64 ) ) 0 1
    : ~ i r 0
    ~ < r 200 {
        : i want + * t 1000 r
        // (a kernel of their own, which all of them build at once)
        ? & ( add_as kit `life_side` x y want ) ( all_are kit y want ) {} { = bad + bad 1 }
        = r + r 1
    }
    ^ bad
}

// Parts of buffers: a copy onto itself, and a view a kernel could not load.
@ parts GpuKit kit → v {
    : i n 1000
    : ( Vec i ) v ( vec_zeroed [i] n )
    : ~ i j 0
    ~ < j n { ( vec_put [i] v j j ) = j + j 1 }
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    ( expect ( gk_dbuf_upload_i kit b v ) `upload` )
    ( expect ( gk_dbuf_copy kit ( gk_buf_view b 1 - n 1 ) ( gk_buf_view b 0 - n 1 ) ) `a copy onto a part of itself` )
    : ( Vec i ) got ( vec_zeroed [i] n )
    ( expect ( gk_dbuf_download_i kit b got ) `download` )
    : ~ b same == 0 ( vec_at [i] got 0 )
    = j 1
    ~ < j n { = same & same == ( vec_at [i] got j ) - j 1 = j + j 1 }
    ( expect same `moved up by one, every element` )
    : GkBuf f ( gk_dbuf_new kit 8 GK_F32 )
    ( expect ( gk_buf_ok ( gk_buf_view_as f 8 2 GK_I64 ) ) `i64s from byte 8` )
    ( expect ! ( gk_buf_ok ( gk_buf_view_as f 4 2 GK_I64 ) ) `none from byte 4` )
    ( expect ! ( gk_buf_ok ( gk_buf_view_as f 2 1 GK_F32 ) ) `no float from byte 2` )
}

// The table of pieces holds addresses: nobody but gk_pieces_put writes it.
@ tables GpuKit kit → v {
    : GkPieces t ( gk_pieces kit 2 4096 )
    : GkBBuf q ( _gk_pieces_tab t )
    : ( Vec u ) evil ( vec_zeroed [u] ( gk_bbuf_len q ) )
    ( expect ! ( gk_bbuf_upload_bytes kit q ( slice_from_vec [u] evil ) ) `no upload into a table` )
    ( expect == 0 . ( _gk_bbuf_span q kit ) dptr `nor a buffer of it` )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_bytes c `q` q )
    ( expect ! ( gk_run_checked_dev kit c `life_table` `ST(q, gid, 1);` 1 64 ) `nor a kernel's store` )
}

// What the gpu package's own calls take a buffer for holds the memory itself:
// here it is all that is left of it.
@ span_of GpuKit kit i kind → GpuBuffer {
    : GpuPinned h ( gk_pinned kit 4096 )
    : GkBuf b ( gk_pinned_buf kit h 0 512 GK_I64 )
    ? == kind 0 { ^ ( _gk_buf_span b kit ) } {}
    ? == kind 1 { ^ ( _gk_hbuf_span ( gk_hbuf_of b 0 2048 F ) kit ) } {}
    ? == kind 2 { ^ ( _gk_bbuf_span ( gk_bbuf_of b 0 4096 ) kit ) } {}
    ? == kind 3 { ^ ( _gk_buf_span ( gk_dbuf_new kit 512 GK_I64 ) kit ) } {}
    ^ ( gpu_pinned_buffer ( gk_gpu kit ) h 0 4096 )
}

@ spans GpuKit kit → v {
    : ( Vec u ) v ( vec_zeroed [u] 4096 )
    ( vec_put [u] v 4095 # u 9 )
    : ~ i k 0
    ~ < k 5 {
        : GpuBuffer s ( span_of kit k )
        ( gk_pool_release kit )
        ( expect == 0 ( gpu_upload_vec s v ) `an upload to memory whose buffers are gone` )
        ( expect == 9 # i ( vec_at [u] ( gpu_download_vec s ) 4095 ) `its bytes` )
        = k + k 1
    }
    : GkBuf census ( gk_dbuf_new ( gk_open_census ) 512 GK_I64 )
    ( expect ( gk_buf_ok census ) `a census kit's buffer` )
}

// The n-th copy is refused: what was started before it is waited for, and the
// next one works.
@ refused GpuKit kit i tell → v {
    : i n 100000
    : ~ i r 0
    : ~ i failed 0
    ~ < r 8 {
        // (half of them beside a capture, during which the context as a whole
        // cannot be waited for)
        ? == r 4 { : b _g ( gpu_graph_begin ( gk_gpu kit ) ) } {}
        : GpuPinned h ( gk_pinned kit * 8 n )
        : GkBuf b ( gk_dbuf_new kit n GK_I64 )
        : ( Vec GkPinCopy ) ups ( one ( gk_buf_view b 0 / n 2 ) h )
        ( vec_append [GkPinCopy] ups ( one ( gk_buf_view b / n 2 / n 2 ) h ) )
        : GkXfer x ( gk_xfer kit ups ( none ) )
        ? == 0 % r 2 { ? ( gk_xfer_wait x ) {} { = failed + failed 1 } } {}
        = r + r 1
    }
    : GpuGraph _g ( gpu_graph_end ( gk_gpu kit ) )
    : ( Vec i ) big ( vec_zeroed [i] 12000000 )
    ( vec_put [i] big 11999999 3 )
    : GkBuf d ( gk_dbuf_new kit 12000000 GK_I64 )
    ? ( gk_dbuf_upload_i kit d big ) {} { = failed + failed 1 }
    ( gpu_staging_free )
    ( expect ( gk_dbuf_upload_i kit d big ) `an upload through the staging pair after that` )
    ( expect ( all_are kit ( gk_buf_view d 11999999 1 ) 3 ) `its last word` )
    ( expect == failed tell `what was waited for told of the copy refused` )
}

// Pieces that come and go while another thread launches over them: a launch
// finds one of them whole, never one that is gone or half of two.
@ ones GpuKit kit i bytes → GpuPinned {
    : GpuPinned h ( gk_pinned kit bytes )
    : ~ i at 0
    ~ < at bytes { ( gpu_pinned_put_i64 h at 4294967297 ) = at + at 8 }
    ^ h
}

@ pieces_come_and_go GpuKit kit → v {
    : i big 262144
    : GkPieces t ( gk_pieces kit 1 big )
    ( expect ( gk_pieces_ok t ) `room for a piece` )
    ( expect ( gk_pieces_put t 0 ( ones kit big ) ) `the first` )
    : GkBuf y ( filled kit 64 0 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_pieces_in c `t` t ) ( gk_call_dev c `y` y )
    : GkLaunch l ( gk_record_dev kit c `life_read` `long long s = 0; for (long long k = 0; k < 65536; k++) s += (long long)LD32(t, k * 4); ST(y, gid, s);` 1 64 )
    ( expect ( gk_launch_ok l ) `record a launch over a piece` )
    // (-1: at it; then how many launches failed, or read something else)
    : Atomic done ( atomic_new -1 )
    : Atomic d ( mem_dup done )
    : GkLaunch theirs ( mem_dup l )
    : GkBuf ty ( mem_dup y )
    : GpuKit tk ( GpuKit_share kit )
    ?? ( thread_spawn_owned \ → v {
        : ~ i bad 0
        : ~ i k 0
        ~ < k 200 { ? & ( gk_replay theirs ) ( all_are tk ty 65536 ) {} { = bad + bad 1 } = k + k 1 }
        ( atomic_store d bad )
    } ) { T th → { ( thread_detach th ) } F _ → { ( atomic_store done 1 ) } }
    : ~ b ok T
    ~ < ( atomic_load done ) 0 { = ok & ok ( gk_pieces_put t 0 ( ones kit big ) ) }
    ( expect ok `each piece takes the place of the last` )
    ( expect == 0 ( atomic_load done ) `every launch meanwhile read one whole piece` )
}

// ── a device that fails ─────────────────────────────────────────────────
//
// Everything here goes while the device is at it still; the stand-in ends the
// program at the first thing released that work under way has.

@ broken_launch → v {
    : GpuKit kit ( gk_open 0 )
    ( gk_pool F )
    ( gk_async kit T )
    : i n 4096
    : GpuPinned h ( gk_pinned kit * 8 n )
    : GkBuf x ( filled kit n 5 )
    : GkBuf z ( gk_pinned_buf kit h 0 n GK_I64 )
    ( expect ( add_as kit `life_break` x z 1 ) `the launch the device fails under` )
    ( expect ! ( gk_sync kit ) `nobody can wait for it` )
}

@ broken_graph → v {
    : GpuKit kit ( gk_open 0 )
    ( gk_pool F )
    : i n 4096
    : GkBuf x ( filled kit n 5 )
    : GkBuf y ( filled kit n 0 )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_i64 c `a` 1 )
    : GkLaunch l ( gk_record_dev kit c `life_break` `ST(y, gid, LD(x, gid) + a);` ( gk_grid n 64 ) 64 )
    ( gk_async kit T )
    ( expect ( gpu_graph_begin ( gk_gpu kit ) ) `begin a capture` )
    : b ok ( gk_replay l )
    : GpuGraph g ( gpu_graph_end ( gk_gpu kit ) )
    ( expect & ok ( gpu_graph_ok g ) `a graph` )
    ( expect == 0 ( gpu_graph_start ( gk_gpu kit ) g ) `the graph the device fails under` )
    ( expect ! ( gpu_graph_wait ( gk_gpu kit ) ) `nobody can wait for it` )
    ( expect ! ( gpu_graph_wait ( gk_gpu kit ) ) `nor for asking twice` )
}

@ broken_transfer → v {
    : GpuKit kit ( gk_open 0 )
    ( gk_pool F )
    : i n 100000
    : GpuPinned h ( gk_pinned kit * 8 n )
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    : ( Vec GkPinCopy ) ups ( one ( gk_buf_view b 0 / n 2 ) h )
    ( vec_append [GkPinCopy] ups ( one ( gk_buf_view b / n 2 / n 2 ) h ) )
    : GkXfer x ( gk_xfer kit ups ( none ) )
    ( expect ! ( gk_xfer_wait x ) `a transfer of which one copy was refused` )
}

@ broken_upload → v {
    : GpuKit kit ( gk_open 0 )
    ( gk_pool F )
    : ( Vec i ) big ( vec_zeroed [i] 12000000 )
    : GkBuf d ( gk_dbuf_new kit 12000000 GK_I64 )
    ( expect ! ( gk_dbuf_upload_i kit d big ) `an upload of which one copy was refused` )
    ( gpu_staging_free )
}

@ broken i what → v {
    ? == what 1 { ( broken_launch ) } {}
    ? == what 2 { ( broken_transfer ) } {}
    ? == what 3 { ( broken_upload ) } {}
    ? == what 4 { ( broken_graph ) } {}
    // (the device gets on with what it has: it must all be there)
    ( sleep_ms 300 )
}

@ main → i {
    : GpuKit kit ( gk_open 0 )
    ? ( gk_ok kit ) {} { ( nurl_println `life|SKIP no device` ) ^ 0 }
    ? ( add kit ( filled kit 64 1 ) ( filled kit 64 0 ) 1 ) {} { ( nurl_println `life|SKIP no compiler` ) ^ 0 }
    : i what ?? ( env_get `LIFE_BREAK` ) { T v → ( nurl_str_to_int ( string_data v ) ) F → 0 }
    ? != what 0 {
        ( broken what )
        ? == g_bad 0 { ( nurl_println `life|ok broken` ) } {}
        ^ ? == g_bad 0 0 1
    } {}
    : i tell ?? ( env_get `LIFE_COPY` ) { T v → ( nurl_str_to_int ( string_data v ) ) F → -1 }
    ? >= tell 0 { ( refused kit tell ) } {
        ? ( gpu_is_cpu ) {} { ( graphs ) }
        ( launches kit )
        ( no_such_device kit )
        ( side_by_side )
        ( parts kit )
        ( tables kit )
        ( spans kit )
        ( pieces_come_and_go kit )
    }
    ? == g_bad 0 { ( nurl_print `life|ok ` ) ( nurl_print ( gk_backend kit ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int g_n ) ) ( nurl_print ` checks\n` ) } {}
    ^ ? == g_bad 0 0 1
}
