// tests/multidev.nu — two devices in one process. A buffer lives on the
// device of the kit it was allocated through: a transfer goes through that
// device whatever kit it is asked of, a checked launch on another device's
// kit refuses it (rather than handing a kernel an address it cannot use),
// gk_dbuf_copy across the two is a peer copy, ordered after both devices'
// earlier work (autosync on, and off on both kits with work pending on
// both), and a graph is captured and replayed on its own device's
// stream while the other device was used last. Prints `ok …` / `FAIL …`
// lines and a summary; SKIP with fewer than two CUDA devices.
//
// (It is the two-device test of the gpu layer too: every call through a
// gpu handle binds the handle's context, and gpukit's transfers, launches
// and copies are those calls. It needs no `unsafe`.)
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/checked.nu`
$ `src/dev.nu`

: ~ i g_fail 0

@ check b cond s name → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println name )
}

// y ← a·y + b over the whole buffer, on `kit`.
@ axpb GpuKit kit GkBuf y f a f b → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `y` y )
    ( gk_call_f64 c `a` a )
    ( gk_call_f64 c `b` b )
    ( gk_call_i64 c `n` ( gk_buf_len y ) )
    : b ok ( gk_run_checked_dev kit c `axpb` `if (gid < n) { ST(y, gid, a * LD(y, gid) + b); }` ( gk_grid ( gk_buf_len y ) 256 ) 256 )
    ? ok {} { ( nurl_print `    (` ) ( nurl_print ( gk_checked_error c ) ) ( nurl_println `)` ) }
    ^ ok
}

// The same launch, recorded (gk_record_dev) to be made later — inside a
// graph capture, where nothing but the launch itself may run.
@ axpb_rec GpuKit kit GkBuf y f a f b → GkLaunch {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `y` y )
    ( gk_call_f64 c `a` a )
    ( gk_call_f64 c `b` b )
    ( gk_call_i64 c `n` ( gk_buf_len y ) )
    ^ ( gk_record_dev kit c `axpb` `if (gid < n) { ST(y, gid, a * LD(y, gid) + b); }` ( gk_grid ( gk_buf_len y ) 256 ) 256 )
}

@ same ( Vec f ) got ( Vec f ) want → b {
    ? != ( vec_len [f] got ) ( vec_len [f] want ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [f] got ) {
        ? != ( vec_at [f] got k ) ( vec_at [f] want k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A graph being captured on device 0 is device 0's alone: device 1 orders its
// transfers behind its own graphs, launches and marshals as ever, and what it
// launches is no part of the graph.
@ across GpuKit k0 GpuKit k1 → v {
    : i n 50000
    : GkBuf y ( gk_dbuf_new k1 n GK_F32 )
    : GkBuf z ( gk_dbuf_new k0 n GK_F32 )
    ( check & ( gk_dbuf_upload k1 y ( vec_zeroed [f] n ) ) ( gk_dbuf_upload k0 z ( vec_zeroed [f] n ) ) `zeros on both devices` )
    : GpuPinned h ( gk_pinned k1 * 4 n )
    // 40 launches: long under way when the transfer is asked for
    : GkLaunch one ( axpb_rec k1 y 1.0 1.0 )
    ( gk_async k1 T )
    ? ( gpu_graph_begin ( gk_gpu k1 ) ) {} { ( check F `begin a capture on device 1` ) ^ }
    : ~ b ok T
    : ~ i r 0
    ~ < r 40 { = ok & ok ( gk_replay one ) = r + r 1 }
    : GpuGraph slow ( gpu_graph_end ( gk_gpu k1 ) )
    ( check & ok ( gpu_graph_ok slow ) `a graph of 40 launches on device 1` )
    ( check ( gpu_graph_begin ( gk_gpu k0 ) ) `begin a capture on device 0` )
    ( check ! ( gpu_graph_ok ( gpu_graph_end ( gk_gpu k1 ) ) ) `an end on device 1 is not device 0's` )
    ( check & ( gpu_recording ( gk_gpu k0 ) ) ! ( gpu_recording ( gk_gpu k1 ) ) `which still captures, and it alone` )
    ( check == 0 ( gpu_graph_start ( gk_gpu k1 ) slow ) `start device 1's graph meanwhile` )
    : ( Vec GkPinCopy ) dn ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] dn @ GkPinCopy { ( mem_dup y ) ( gpu_pinned_share h ) 0 } )
    ( check ( gk_xfer_wait ( gk_xfer k1 ( vec_new [GkPinCopy] ) dn ) ) `a download from device 1` )
    : ( Slice f32 ) got ( gpu_pinned_f32_at h 0 n )
    ( check & == 40.0 # f ( slice_at [f32] got 0 ) == 40.0 # f ( slice_at [f32] got - n 1 ) `it came behind device 1's graph` )
    ( gk_async k1 F )
    ( check ( gk_replay one ) `a launch on device 1, run at once` )
    : ( Vec f ) back ( vec_zeroed [f] n )
    ( check & ( gk_dbuf_download k1 y back ) == 41.0 ( vec_at [f] back 7 ) `and its result` )
    : ( Vec f ) xs ( vec_zeroed [f] 8 )
    : ( Vec f ) os ( vec_zeroed [f] 8 )
    ( check & ( gk_map_f k1 `plus2` os xs `x+2.0` ) == 2.0 ( vec_at [f] os 7 ) `a kernel over host memory on device 1` )
    // (nothing of device 1's went into it: an empty graph changes nothing)
    : GpuGraph none ( gpu_graph_end ( gk_gpu k0 ) )
    ( check == 0 ( gpu_graph_launch ( gk_gpu k0 ) none ) `end and replay device 0's` )
    ( check & ( gk_dbuf_download k1 y back ) == 41.0 ( vec_at [f] back 7 ) `device 1's buffer is as it was` )
}

@ main → i {
    : GpuKit k0 ( gk_open 0 )
    ? & ( gk_ok k0 ) != 0 ( nurl_str_eq ( gk_backend k0 ) `cuda` ) {} { ( nurl_println `SKIP no CUDA device` ) ^ 0 }
    ? < ( gpu_device_count ) 2 { ( nurl_println `SKIP fewer than two CUDA devices` ) ^ 0 } {}
    : GpuKit k1 ( gk_open 1 )
    ? ( gk_ok k1 ) {} { ( nurl_println `SKIP device 1 does not open` ) ^ 0 }
    : i n 50000
    : ~ ( Vec f ) x ( vec_new [f] )
    : ~ i j 0
    ~ < j n { ( vec_push [f] x # f % j 977 ) = j + j 1 }
    : GkBuf b0 ( gk_dbuf_new k0 n GK_F32 )
    : GkBuf b1 ( gk_dbuf_new k1 n GK_F32 )
    // device 1's buffer, uploaded and read back through device 0's kit
    ( check ( gk_dbuf_upload k0 b1 x ) `upload a device-1 buffer through device 0's kit` )
    : ~ ( Vec f ) back ( vec_zeroed [f] n )
    ( check ( gk_dbuf_download k0 b1 back ) `download it through device 0's kit` )
    ( check ( same back x ) `device 1 holds exactly what was uploaded` )
    // a launch on the wrong device's kit is refused, on its own one runs
    ( check ! ( axpb k0 b1 2.0 1.0 ) `a checked launch on device 0 refuses device 1's buffer` )
    ( check ( axpb k1 b1 2.0 1.0 ) `the same launch on device 1 runs` )
    // device 1 → device 0, then a launch on device 0
    ( check ( gk_dbuf_copy k0 b0 b1 ) `copy device 1 → device 0` )
    ( check ( axpb k0 b0 3.0 0.0 ) `a launch on device 0 over the copy` )
    ( check ( gk_dbuf_download k1 b0 back ) `download device 0's buffer through device 1's kit` )
    : ~ ( Vec f ) want ( vec_new [f] )
    = j 0
    ~ < j n { ( vec_push [f] want * 3.0 + * 2.0 # f % j 977 1.0 ) = j + j 1 }
    ( check ( same back want ) `x = 3(2x + 1): launch, peer copy and launch ran in order` )
    // the same with both kits async, so no autosync orders anything: work
    // pending on device 1 (the source) and on device 0 (the destination,
    // c0 ← 5x + 7) when the copy is submitted, and a launch on device 0
    // after it. Only the copy's own ordering gives 3(2x + 1): a copy ahead
    // of the source's launch, behind the destination's or the next launch
    // ahead of it each leaves another value.
    : GkBuf c0 ( gk_dbuf_new k0 n GK_F32 )
    : GkBuf c1 ( gk_dbuf_new k1 n GK_F32 )
    ( check & ( gk_dbuf_upload k0 c0 x ) ( gk_dbuf_upload k1 c1 x ) `upload the async pair` )
    ( gk_async k0 T )
    ( gk_async k1 T )
    : b l1 ( axpb k1 c1 2.0 1.0 )
    : b l0 ( axpb k0 c0 5.0 7.0 )
    : b cp ( gk_dbuf_copy k0 c0 c1 )
    : b l2 ( axpb k0 c0 3.0 0.0 )
    ( gk_async k0 F )
    ( gk_async k1 F )
    ( check & ( gk_sync k0 ) ( gk_sync k1 ) `sync both devices after the async run` )
    ( check & & & l1 l0 cp l2 `launch, launch, peer copy and launch, both kits async` )
    ( check ( gk_dbuf_download k0 c0 back ) `download the async copy's destination` )
    ( check ( same back want ) `x = 3(2x + 1) async: the copy waited for both devices' pending work` )
    // a graph captured on device 1's own stream, with device 0 used last,
    // and replayed there: device 1's buffer, 2x + 1, becomes 2(2x + 1) + 1
    : GkLaunch rec ( axpb_rec k1 b1 2.0 1.0 )
    ( check ( gk_launch_ok rec ) `record a launch on device 1` )
    : Gpu g1 ( gk_gpu k1 )
    // (device 1's kit runs async across the capture: an autosync after the
    // replay would synchronize the capturing stream and void the capture)
    ( gk_async k1 T )
    ? ( gpu_graph_begin g1 ) {
        : b replayed ( gk_replay rec )
        : GpuGraph gr ( gpu_graph_end g1 )
        ( gk_async k1 F )
        ( check & replayed ( gpu_graph_ok gr ) `capture it as a graph on device 1` )
        ( check ( gk_dbuf_download k0 b0 back ) `use device 0 in between` )
        ( check == 0 ( gpu_graph_launch g1 gr ) `replay the graph on device 1` )
        ( check ( gk_dbuf_download k1 b1 back ) `download device 1's buffer` )
        : ~ ( Vec f ) want2 ( vec_new [f] )
        = j 0
        ~ < j n { ( vec_push [f] want2 + * 2.0 + * 2.0 # f % j 977 1.0 1.0 ) = j + j 1 }
        ( check ( same back want2 ) `the graph ran once, on device 1` )
    } { ( gk_async k1 F ) ( check F `begin a capture on device 1` ) }
    ( across k0 k1 )
    ? == g_fail 0 { ( nurl_println `ALL PASS` ) ^ 0 } {}
    ( nurl_print ( nurl_str_int g_fail ) ) ( nurl_println ` FAILED` )
    ^ 1
}
