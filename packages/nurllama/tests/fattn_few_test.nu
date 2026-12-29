// nurllama/tests/fattn_few_test.nu — attention of the few positions a
// verification of drafts evaluates (lk_fattn): together, going through the keys
// once where the kernel can, against each position by itself — random queries,
// keys and values, heads of 64, 128 and 256, one to six query heads a kv head,
// f16, q8 and q4 rows, from the first key on.
//
// The two split the keys at other places: an output may differ by 1e-5 of the
// largest one.
//
// Run from the package root (it needs a CUDA device):
//   ./tests/fattn_few_test.sh

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/time.nu`
$ `deps/gpu/src/gpu.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `src/kernels.nu`

: ~ i g_seed 88172645463325252

@ rnd → f {
    = g_seed & + * g_seed 6364136223846793005 1442695040888963407 9223372036854775807
    ^ - / # f % >> g_seed 17 65536 32768.0 1.0
}

@ noise GpuKit kit i n → GkBuf {
    : ( Vec f ) v ( vec_zeroed [f] n )
    : ~ i k 0
    ~ < k n { ( vec_set [f] v k ( rnd ) ) = k + k 1 }
    : GkBuf b ( gk_dbuf_new kit n GK_F32 )
    : b _u ( gk_dbuf_upload kit b v )
    ^ b
}

: ~ i g_bad 0

: ~ i g_ran 0

// `batch` positions behind `past` rows; `time`: say how long the two took.
@ one GpuKit kit i kvt i hd i nh i nkv i past i batch b time → v {
    : i kvd * nkv hd
    : i row * nh hd
    : i keys + past batch
    : i words / + * keys ( lk_kv_row_bytes kvt kvd ) 3 4
    : GkBuf q ( noise kit * batch row )
    : GkBuf kf ( noise kit * keys kvd )
    : GkBuf vf ( noise kit * keys kvd )
    : GkBuf kc ( gk_dbuf_new kit words GK_F32 )
    : GkBuf vc ( gk_dbuf_new kit words GK_F32 )
    : GkBuf a ( gk_dbuf_new kit * batch row GK_F32 )
    : GkBuf b ( gk_dbuf_new kit * batch row GK_F32 )
    : ~ i pl ( lk_fattn_part_len 1 nh nkv hd )
    : i pb ( lk_fattn_part_len batch nh nkv hd )
    ? > pb pl { = pl pb } {}
    : GkBuf part ( gk_dbuf_new kit pl GK_F32 )
    : ~ ( Vec GkLaunch ) f ( vec_new [GkLaunch] )
    : ~ b ok ? == kvt 16 & ( lk_kv_put16 kit kc kf 0 kvd * keys kvd f ) ( lk_kv_put16 kit vc vf 0 kvd * keys kvd f )
    & ( lk_kv_putq kit kvt kc kf 0 * keys kvd kvd f ) ( lk_kv_putq kit kvt vc vf 0 * keys kvd kvd f )
    : f scale / 4.0 # f hd
    : ~ ( Vec GkLaunch ) p ( vec_new [GkLaunch] )
    = ok & ok ( lk_fattn kit kvt q kc vc a part nh nkv hd + past 1 batch scale 0 1 p )
    : ~ ( Vec GkLaunch ) t ( vec_new [GkLaunch] )
    : ~ i k 0
    ~ < k batch {
        = ok & ok ( lk_fattn kit kvt ( gk_buf_view q * k row row ) kc vc ( gk_buf_view b * k row row ) part nh nkv hd + + past 1 k 1 scale 0 1 t )
        = k + k 1
    }
    = ok & & & ok ( lk_run f ) ( lk_run p ) ( lk_run t )
    : ( Vec f ) x ( vec_zeroed [f] * batch row )
    : ( Vec f ) y ( vec_zeroed [f] * batch row )
    = ok & & ok ( gk_dbuf_download kit a x ) ( gk_dbuf_download kit b y )
    : ~ f top 0.0
    : ~ f far 0.0
    = k 0
    ~ < k ( vec_len [f] x ) {
        : f u ( vec_at [f] x k )
        : f w ( vec_at [f] y k )
        : f m ? < w 0.0 - 0.0 w w
        : f e ? < u w - w u - u w
        ? > m top { = top m } {}
        ? > e far { = far e } {}
        // (a NaN fails the case, whatever comes after it)
        ? == e e {} { = ok F }
        = k + k 1
    }
    : f rel ? > top 0.0 / far top 1.0
    : b good & ok <= rel 0.00001
    = g_ran + g_ran 1
    ? good {} { = g_bad + g_bad 1 }
    ? | ! good time {
        : ~ String s ( string_from ? good `ok   kv ` `FAR  kv ` )
        ( string_push_int s kvt ) ( string_push_str s ` heads ` ) ( string_push_int s nh ) ( string_push_str s `/` ) ( string_push_int s nkv ) ( string_push_str s ` of ` ) ( string_push_int s hd )
        ( string_push_str s ` behind ` ) ( string_push_int s past ) ( string_push_str s `, positions ` ) ( string_push_int s batch )
        ( string_push_str s `: ` ) ( string_push_float s rel )
        ? time {
            : ~ i kind 0
            ~ < kind 2 {
                : b _s ( gk_sync kit )
                : i t0 ( monotonic_ns )
                = k 0
                ~ < k 20 { : b _r ( lk_run ? == kind 0 p t ) = k + k 1 }
                : b _s2 ( gk_sync kit )
                ( string_push_str s ? == kind 0 `, us together ` `, one by one ` )
                ( string_push_int s / - ( monotonic_ns ) t0 20000 )
                = kind + kind 1
            }
        } {}
        ( nurl_println ( string_data s ) )
    } {}
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? & ( gk_ok kit ) != 0 ( nurl_str_eq ( gk_backend kit ) `cuda` ) {} { ( nurl_println `no CUDA device` ) ^ 0 }
    : ( Vec i ) kv ( vec_new [i] )
    ( vec_push [i] kv 16 ) ( vec_push [i] kv 8 ) ( vec_push [i] kv 4 )
    : ( Vec i ) past ( vec_new [i] )
    ( vec_push [i] past 0 ) ( vec_push [i] past 1 ) ( vec_push [i] past 15 ) ( vec_push [i] past 777 ) ( vec_push [i] past 4095 )
    : ~ i t 0
    ~ < t 3 {
        : i kvt ( vec_at [i] kv t )
        : ~ i h ? == kvt 16 64 128
        ~ <= h 256 {
            : ~ i g 1
            ~ <= g 6 {
                : ~ i n 0
                ~ < n 5 {
                    : ~ i b 2
                    ~ <= b 5 {
                        ( one kit kvt h * 2 g 2 ( vec_at [i] past n ) b F )
                        = b + b 1
                    }
                    = n + n 1
                }
                = g + g ? == g 1 2 3
            }
            = h * h 2
        }
        = t + t 1
    }
    : ~ i b 1
    ~ <= b 4 { ( one kit 16 128 24 8 65536 b T ) = b + b 1 }
    ( nurl_print_int - g_ran g_bad ) ( nurl_print ` of ` ) ( nurl_print_int g_ran ) ( nurl_println ` as one at a time` )
    ^ ? == g_bad 0 0 1
}
