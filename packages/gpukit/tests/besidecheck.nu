// tests/besidecheck.nu — the host going on while the device works: graphs
// started without waiting (gpu_graph_start), marks between them (gk_mark),
// transfers behind a mark (gk_xfer_after) and page-locked memory as a
// kernel's buffer (gk_pinned_buf). Every ordinary operation waits for the
// graphs started before it; a transfer behind a mark does not. And work
// behind a transfer that is not waited for: a graph that reads what it brings
// (gk_graph_behind), a second one over what it was read from (gk_xfer_behind).
//   besidecheck  → "beside|ok …" (or what failed), SKIP with no device
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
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

@ filled GpuKit kit i n i x → GkBuf {
    : GkBuf b ( gk_dbuf_new kit n GK_I64 )
    : ( Vec i ) v ( vec_new [i] )
    : ~ i j 0
    ~ < j n { ( vec_push [i] v x ) = j + j 1 }
    : b _u ( gk_dbuf_upload_i kit b v )
    ^ b
}

@ all_are GpuKit kit GkBuf b i n i want → b {
    : ( Vec i ) got ( vec_zeroed [i] n )
    ? ( gk_dbuf_download_i kit b got ) {} { ^ F }
    : ~ i j 0
    ~ < j n { ? != ( vec_at [i] got j ) want { ^ F } {} = j + j 1 }
    ^ T
}

// y[k] ← x[k] + `turns`, one at a time: `turns` sets how long it takes.
@ count_rec GpuKit kit GkBuf x GkBuf y i n i turns → GkLaunch {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `y` y ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `turns` turns )
    ^ ( gk_record_dev kit c `beside_count` `if (gid < n) {
    long long v = LD(x, gid);
    float f = 1.0f;
    for (long long t = 0; t < turns; t++) { f = sqrtf(f + (float)t); v = v + (f > 0.0f ? 1 : 2); }
    ST(y, gid, v);
}` ( gk_grid n 64 ) 64 )
}

// All of `b` against the memory from byte `off` on.
@ one_copy GkBuf b GpuPinned h i off → ( Vec GkPinCopy ) {
    : ( Vec GkPinCopy ) v ( vec_new [GkPinCopy] )
    ( vec_push [GkPinCopy] v @ GkPinCopy { ( mem_dup b ) ( gpu_pinned_share h ) off } )
    ^ v
}

@ graph_of GpuKit kit GkLaunch l → GpuGraph {
    ? ( gpu_graph_begin ( gk_gpu kit ) ) {} { ^ ( gpu_graph_none ) }
    : b ok ( gk_replay l )
    : GpuGraph g ( gpu_graph_end ( gk_gpu kit ) )
    ^ ? ok g ( gpu_graph_none )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `beside|SKIP no device` ) ^ 0 }
    : b cuda != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` )
    : i n 4096
    : GpuPinned h ( gk_pinned kit * 8 * 3 n )
    ? ( gpu_pinned_ok h ) {} { ( nurl_println `beside|SKIP no page-locked memory` ) ^ 0 }

    // the host's memory as a kernel's: read, and written
    : GkBuf hin ( gk_pinned_buf kit h 0 n GK_I64 )
    : GkBuf hout ( gk_pinned_buf kit h * 8 n n GK_I64 )
    ( expect & ( gk_buf_ok hin ) ( gk_buf_ok hout ) `buffers of page-locked memory` )
    ( expect ! ( gk_buf_ok ( gk_pinned_buf kit h * 8 * 2 n + n 1 GK_I64 ) ) `one past its end is none` )
    ( expect ! ( gk_buf_ok ( gk_pinned_buf kit h 4 1 GK_I64 ) ) `one off a word is none` )
    ( expect ! ( gk_buf_ok ( gk_pinned_buf kit h -8 1 GK_I64 ) ) `one before its start is none` )
    ( expect ! ( gk_buf_ok ( gk_pinned_buf kit ( gpu_pinned_none ) 0 1 GK_I64 ) ) `one of no memory is none` )
    : ~ i j 0
    ~ < j n { ( gpu_pinned_put_i64 h * 8 j * 3 j ) ( gpu_pinned_put_i64 h * 8 + n j -1 ) = j + j 1 }
    ( expect ( gk_replay ( count_rec kit hin hout n 5 ) ) `launch over the host's memory` )
    ( expect ( gpu_mark_wait ( gk_mark kit ) ) `mark it and wait` )
    : ~ b same T
    = j 0
    ~ < j n { ? != ( gpu_pinned_i64 h * 8 + n j ) + * 3 j 5 { = same F } {} = j + j 1 }
    ( expect same `the kernel read what the host put, and the host reads what it wrote` )

    // a transfer behind another's uploads: down over what they were read from
    : i big 4194304
    : GpuPinned hb ( gk_pinned kit * 8 big )
    ( expect ( gpu_pinned_ok hb ) `32 MiB of page-locked memory` )
    : GkBuf far ( filled kit big 0 )
    : GkBuf nines ( filled kit big 9 )
    = j 0
    ~ < j big { ( gpu_pinned_put_i64 hb * 8 j 40 ) = j + j 1 }
    : GkXfer x0 ( gk_xfer kit ( one_copy far hb 0 ) ( vec_new [GkPinCopy] ) )
    : GkXfer x1 ( gk_xfer_behind kit x0 ( vec_new [GkPinCopy] ) ( one_copy nines hb 0 ) )
    ( expect & ( gk_xfer_wait x1 ) ( gk_xfer_wait x0 ) `one transfer behind another` )
    ( expect & == ( gpu_pinned_i64 hb 0 ) 9 == ( gpu_pinned_i64 hb * 8 - big 1 ) 9 `the second one's bytes` )
    ( expect ( all_are kit far big 40 ) `the first one read its own before that` )
    // (one that did not start: nothing goes behind it)
    : GkXfer bad ( gk_xfer kit ( one_copy far hb 8 ) ( vec_new [GkPinCopy] ) )
    ( expect ! ( gk_xfer_wait bad ) `a copy past the memory's end` )
    ( expect ! ( gk_graph_behind kit bad ) `no graph behind it` )
    ( expect ! ( gk_launch_behind kit bad ) `no launch behind it` )
    ( expect ! ( gk_xfer_wait ( gk_xfer_behind kit bad ( vec_new [GkPinCopy] ) ( one_copy nines hb 0 ) ) ) `no transfer behind it` )

    // (one that brings nothing: there is nothing to wait for — on its own
    // device; another device's is refused, whatever it carries)
    : GkXfer dn ( gk_xfer kit ( vec_new [GkPinCopy] ) ( one_copy nines hb 0 ) )
    ( expect & ( gk_graph_behind kit dn ) ( gk_xfer_wait dn ) `a graph behind a transfer with no upload` )
    ? & cuda > ( gpu_device_count ) 1 {
        : GpuKit k0 ( gk_open 0 )
        : GpuKit k1 ( gk_open 1 )
        : GkBuf b1 ( filled k1 n 9 )
        : GpuPinned h1 ( gk_pinned k1 * 8 n )
        : GkXfer x1 ( gk_xfer k1 ( vec_new [GkPinCopy] ) ( one_copy b1 h1 0 ) )
        ( expect & ( gk_graph_behind k1 x1 ) ! ( gk_graph_behind k0 x1 ) `another device's transfer is refused` )
        ( expect ( gk_xfer_wait x1 ) `it ended all the same` )
    } {}

    ? cuda {
        // a graph that reads the last of what a transfer brings, started at
        // once; the host's memory written over behind it
        : GkBuf last ( gk_buf_view far - big n n )
        ( gk_async kit T )
        : GpuGraph tail ( graph_of kit ( count_rec kit last hout n 1 ) )
        ( gk_async kit F )
        ( expect ( gpu_graph_ok tail ) `its graph` )
        : ~ b saw T
        : ~ i turn 0
        ~ < turn 8 {
            = j 0
            ~ < j n { ( gpu_pinned_put_i64 hb * 8 + - big n j + 100 turn ) ( gpu_pinned_put_i64 h * 8 + n j -1 ) = j + j 1 }
            : GkXfer u ( gk_xfer kit ( one_copy far hb 0 ) ( vec_new [GkPinCopy] ) )
            = saw & saw ( gk_graph_behind kit u )
            = saw & saw == 0 ( gpu_graph_start ( gk_gpu kit ) tail )
            : GkXfer w ( gk_xfer_behind kit u ( vec_new [GkPinCopy] ) ( one_copy nines hb 0 ) )
            = saw & saw ( gpu_graph_wait ( gk_gpu kit ) )
            = saw & saw & == ( gpu_pinned_i64 h * 8 n ) + 101 turn == ( gpu_pinned_i64 h * 8 - * 2 n 1 ) + 101 turn
            = saw & saw & ( gk_xfer_wait w ) == ( gpu_pinned_i64 hb * 8 - big 1 ) 9
            = turn + turn 1
        }
        ( expect saw `a graph behind a transfer reads what it brought` )

        // … and so does a launch that is no graph
        ( gk_async kit T )
        : GkLaunch one ( count_rec kit last hout n 1 )
        = saw T
        = turn 0
        ~ < turn 8 {
            = j 0
            ~ < j n { ( gpu_pinned_put_i64 hb * 8 + - big n j + 200 turn ) ( gpu_pinned_put_i64 h * 8 + n j -1 ) = j + j 1 }
            : GkXfer u ( gk_xfer kit ( one_copy far hb 0 ) ( vec_new [GkPinCopy] ) )
            = saw & saw ( gk_launch_behind kit u )
            = saw & saw ( gk_replay one )
            = saw & saw ( gk_sync kit )
            = saw & saw & == ( gpu_pinned_i64 h * 8 n ) + 201 turn == ( gpu_pinned_i64 h * 8 - * 2 n 1 ) + 201 turn
            = turn + turn 1
        }
        ( gk_async kit F )
        ( expect saw `a launch behind a transfer reads what it brought` )

        : GkBuf a ( filled kit n 10 )
        : GkBuf b ( filled kit n 0 )
        : GkBuf c ( filled kit n 0 )
        : GkBuf d ( filled kit n 0 )
        ( gk_async kit T )
        : GpuGraph quick ( graph_of kit ( count_rec kit a hout n 7 ) )  // the answer: 17
        // ($BESIDE_TURNS: fewer for a device that is slow already)
        : i turns ?? ( env_get `BESIDE_TURNS` ) { T v → ( nurl_str_to_int ( string_data v ) ) F → 3000000 }
        : GpuGraph slow ( graph_of kit ( count_rec kit a b n turns ) )
        : GpuGraph more ( graph_of kit ( count_rec kit b d n 1 ) )
        ( gk_async kit F )
        ( expect & & ( gpu_graph_ok quick ) ( gpu_graph_ok slow ) ( gpu_graph_ok more ) `three graphs` )
        : Gpu g ( gk_gpu kit )
        // how long the slow one takes
        : i t0 ( monotonic_ns )
        ( expect == 0 ( gpu_graph_launch g slow ) `the slow graph, waited for` )
        : i whole - ( monotonic_ns ) t0
        ( expect ( all_are kit b n + turns 10 ) `its result` )
        // started: the host goes on, the answer comes at the mark, a
        // transfer runs behind the mark, all while the slow one works
        = j 0
        ~ < j n { ( gpu_pinned_put_i64 h * 8 + n j -1 ) ( gpu_pinned_put_i64 h * 8 + * 2 n j 77 ) = j + j 1 }
        : i t1 ( monotonic_ns )
        ( expect == 0 ( gpu_graph_start g quick ) `start the quick graph` )
        : GpuMark m ( gk_mark kit )
        ( expect & == 0 ( gpu_graph_start g slow ) == 0 ( gpu_graph_start g more ) `start two more behind it` )
        ( expect ( gpu_mark_wait m ) `wait for the mark` )
        ( expect & == ( gpu_pinned_i64 h * 8 n ) 17 == ( gpu_pinned_i64 h * 8 - * 2 n 1 ) 17 `the answer is there` )
        : ( Vec GkPinCopy ) up ( vec_new [GkPinCopy] )
        ( vec_push [GkPinCopy] up @ GkPinCopy { ( mem_dup c ) ( gpu_pinned_share h ) * 16 n } )
        ( expect ( gk_xfer_wait ( gk_xfer_after kit m up ( vec_new [GkPinCopy] ) ) ) `a transfer behind the mark` )
        : i early - ( monotonic_ns ) t1
        ( expect < early / whole 2 `all that before the slow graph is over` )
        // an ordinary operation waits: d has both graphs' work
        ( expect ( all_are kit d n + turns 11 ) `a download waits for the graphs started` )
        ( expect ( all_are kit c n 77 ) `the transfer's bytes` )
        ( expect ( gpu_graph_wait g ) `nothing left to wait for` )
        // … and one on another thread, while this one waits as well: neither
        // reads before the graphs are over
        : ~ b both T
        : ~ i r 0
        ~ < r 6 {
            ( expect & == 0 ( gpu_graph_start g slow ) == 0 ( gpu_graph_start g more ) `start two for two threads` )
            : ( Arc ( Locked i ) ) seen ( arc_new [( Locked i )] ( locked_new [i] 0 ) )
            : ( Arc ( Locked i ) ) theirs ( arc_clone [( Locked i )] seen )
            : GpuKit k2 ( GpuKit_share kit )
            : GkBuf d2 ( mem_dup d )
            ?? ( thread_spawn \ → v { ( locked_set [i] ( arc_get [( Locked i )] theirs ) ? ( all_are k2 d2 4096 + turns 11 ) 1 2 ) } ) {
                T t → {
                    = both & both ( all_are kit d n + turns 11 )
                    : i _j ( thread_join t )
                }
                F _ → { = both F }
            }
            = both & both == 1 ( locked_get [i] ( arc_get [( Locked i )] seen ) )
            : b _z ( gk_dbuf_upload_i kit d ( vec_zeroed [i] n ) )
            = r + r 1
        }
        ( expect both `two threads each wait for the graphs` )
        // … a launch too, and an upload
        ( expect == 0 ( gpu_graph_start g slow ) `start it again` )
        ( expect ( gk_replay ( count_rec kit b c n 1 ) ) `a launch behind it` )
        ( expect ( all_are kit c n + turns 11 ) `read the graph's result` )
        ( expect == 0 ( gpu_graph_start g slow ) `and again` )
        : GkBuf z ( filled kit n 5 )
        ( expect & ( gk_dbuf_copy kit b z ) ( all_are kit b n 5 ) `a copy over its output comes after it` )
        ( expect ( gpu_graph_wait g ) `wait` )
    } {}
    ? == g_bad 0 {
        ( nurl_print `beside|ok ` ) ( nurl_print ( gk_backend kit ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int g_n ) ) ( nurl_print ` checks\n` )
    } {}
    ^ ? == g_bad 0 0 1
}
