$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `deps/image/src/image.nu`
$ `src/pathtrace.nu`

@ main → i {
    : ~ Scene sc ( scene_new `valley` )
    : i rock ( scene_material sc ( material_new `rock` ( v3 0.22 0.2 0.18 ) 0.0 0.85 ) )
    : i grass ( scene_material sc ( material_new `grass` ( v3 0.07 0.11 0.025 ) 0.0 0.9 ) )
    : i snow ( scene_material sc ( material_new `snow` ( v3 0.85 0.88 0.92 ) 0.0 0.6 ) )
    : i n 1024
    : ~ Ground g ( ground_new `land` n n 8.0 )
    ( vec_push [i] . g layers rock ) ( vec_push [i] . g layers grass ) ( vec_push [i] . g layers snow )
    : ~ i k 0
    ~ < k * n n {
        : f x * 0.0011 * 8.0 # f - % k n 512
        : f z * 0.0011 * 8.0 # f - / k n 512
        : f r ( ridge3 11 ( v3 x 0.0 z ) 9 2.05 0.5 )
        : f far_ ( f_smoothstep 0.15 1.6 ( float_sqrt + * x x * z z ) )
        : f h - * 1500.0 * r * r + 0.15 * 0.85 far_ 60.0
        ( vec_put [f32] . g height k # f32 h )
        ( vec_push [f32] . g water # f32 20.0 )
        = k + k 1
    }
    = k 0
    ~ < k * n n {
        : f x + . g x0 * . g cell # f % k n
        : f z + . g z0 * . g cell # f / k n
        : V3 nr ( ground_normal g x z )
        : f h # f ( vec_at [f32] . g height k )
        : f sn * ( f_smoothstep 380.0 560.0 + h * 120.0 ( fbm3 3 ( v3 * x 0.01 0.0 * z 0.01 ) 4 2.0 0.5 ) ) ( f_smoothstep 0.62 0.8 . nr y )
        : f gr * ( f_smoothstep 0.7 0.88 . nr y ) - 1.0 sn
        ( vec_push [u] . g kinds # u # i * 255.0 - - 1.0 sn gr ) ( vec_push [u] . g kinds # u # i * 255.0 gr ) ( vec_push [u] . g kinds # u # i * 255.0 sn ) ( vec_push [u] . g kinds # u 0 )
        = k + k 1
    }
    = . g bumps 0.12
    = . . g wet wave 0.08
    = . . g wet time 3.0
    : f ey + 60.0 ( f_max 20.0 ( ground_at g -100.0 700.0 ) )
    : i _g ( scene_ground sc g )
    : i arg ? > ( nurl_argv_count ) 2 ( nurl_str_to_int ( nurl_argv_get 2 ) ) 20
    : f el * 0.0174532925 # f arg
    = . sc sky ( sky_physical ( v3 * 0.35 ( float_cos el ) ( float_sin el ) - 0.0 * 0.93 ( float_cos el ) ) 1.6 )
    = . . . sc sky clouds cover ? > ( nurl_argv_count ) 3 * 0.01 # f ( nurl_str_to_int ( nurl_argv_get 3 ) ) 0.42
    : f up ? > ( nurl_argv_count ) 4 # f ( nurl_str_to_int ( nurl_argv_get 4 ) ) 60.0
    = . . . sc sky mist density 0.0006
    = . . . sc sky mist base 20.0
    = . . . sc sky mist depth 45.0
    : i cam ( scene_camera sc ( camera_new `cam` 0.7 ) )
    : i cn ( scene_put_as sc `cam` ( camera_at cam ) ( aff_look ( v3 -100.0 ey 700.0 ) ( v3 260.0 + ey up -900.0 ) ( v3 0.0 1.0 0.0 ) ) )
    : GpuKit kit ( gk_open_best )
    : i t1 ( monotonic_ns )
    : ~ Render r ?? ( render_new kit sc 1280 720 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t1 1000000 ) ) ( nurl_println ` ms to bake` )
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 1 ) {} { ^ 1 }
    : b _b ( render_begin r )
    : i t0 ( monotonic_ns )
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 128 ) {} { ^ 1 }
    ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_println ` ms` )
    : ~ Look l ( look_new )
    = . l exposure ( film_exposure r )
    ( nurl_println ( nurl_str_float . l exposure ) )
    : Image im ( film_image r l )
    : !v IoErr _w ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode im ) )
    ^ 0
}
