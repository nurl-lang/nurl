// fluid3d/tests/look_smoke.nu — smoke round a ball, in a box that goes along with it or in
// a large one, drawn by view.nu.
//
//   look_smoke out/prefix [1: goes along] [cells a metre] [wind]

$ `stdlib/std/time.nu`
$ `src/fluid3d.nu`
$ `tests/view.nu`

@ arg i k f d → f { ^ ?? ( float_parse ( nurl_argv_get k ) ) { T x → x F _e → d } }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : b fit > ( arg 2 1.0 ) 0.0
    : f cell / 1.0 ( arg 3 48.0 )
    : f wind ( arg 4 0.0 )
    : ~ Smoke s ? fit ( smoke_new kit ( v3 -0.5 0.0 -0.5 ) ( v3 1.0 1.0 1.0 ) cell ) ( smoke_new kit ( v3 -1.5 0.0 -1.5 ) ( v3 3.0 8.0 3.0 ) cell )
    = . s wind ( v3 wind 0.0 0.0 )
    = . s gust 0.6
    : i _p ( smoke_puff s ( puff_new ( v3 0.0 0.2 0.0 ) 0.15 ) )
    : ~ Obstacles o ( obstacles_new )
    : i ball ( obstacles_ball o ( v3 0.0 1.4 0.0 ) 0.35 )
    : b _o ( smoke_obstacles s o )
    : ~ i k 1
    : ~ i worst 0
    : i t0 ( monotonic_ns )
    ~ <= k 96 {
        ? fit { ? ( smoke_fit s 0.35 @ Box3 { ( v3 -4.0 0.0 -2.0 ) ( v3 8.0 8.0 2.0 ) } ) {} { ( nurl_println `fit failed` ) } } {}
        ? ( smoke_step s / 1.0 24.0 ) {} { ( nurl_println `failed` ) ^ 1 }
        ? == 0 % k 32 {
            ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` box ` ) ( nurl_print ( nurl_str_int . s nx ) ) ( nurl_print `×` ) ( nurl_print ( nurl_str_int . s ny ) ) ( nurl_print `×` ) ( nurl_print ( nurl_str_int . s nz ) ) ( nurl_print ` ms so far ` ) ( nurl_println ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) )
            : View e @ View { ( v3 1.0 1.9 9.0 ) ( v3 ? > wind 0.0 1.3 0.0 1.9 0.0 ) 0.6 600 600 ( v3 1.0 1.2 0.6 ) ( v3 0.18 0.24 0.34 ) 1.2 }
            : b _i ( view_volume kit ( smoke_volume s `x` ) . s from e ( nurl_str_cat ( nurl_str_cat ( nurl_argv_get 1 ) ( nurl_str_int k ) ) `.png` ) )
        } {}
        = k + k 1
    }
    ^ 0
}
