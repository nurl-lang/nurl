// tests/map.nu — a map of the land from above, shaded, to look at.
//   map <out.png> [seed]
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `deps/image/src/image.nu`
$ `src/terrain.nu`
$ `src/water.nu`

@ shade ( Vec f32 ) h ( Vec f32 ) wa i n f cell → Image {
    : i m 1024
    : i st / n m
    : ( Vec u ) px ( vec_new [u] )
    : RowSpan s ( grid_span h 0.999 )
    : ~ i k 0
    ~ < k * m m {
        : i x * st % k m
        : i z * st / k m
        : i x1 ? < + x 1 n + x 1 x
        : i z1 ? < + z 1 n + z 1 z
        : f a # f ( vec_at [f32] h + * z n x )
        : f dx / - # f ( vec_at [f32] h + * z n x1 ) a cell
        : f dz / - # f ( vec_at [f32] h + * z1 n x ) a cell
        : f l ( f_clamp + 0.25 * 0.75 / + + 0.75 * 0.55 dx * 0.45 dz ( float_sqrt + 1.0 + * dx dx * dz dz ) 0.05 1.0 )
        : f t / - a . s lo ( f_max 1.0 - . s hi . s lo )
        : f d - # f ( vec_at [f32] wa + * z n x ) a
        ? > d 0.0 { : f q ( float_exp * -0.15 d ) ( vec_push [u] px # u # i + 10.0 * 60.0 q ) ( vec_push [u] px # u # i + 40.0 * 90.0 q ) ( vec_push [u] px # u # i + 110.0 * 90.0 q ) = k + k 1 continue } {}
        ( vec_push [u] px # u # i * 255.0 ( f_min 1.0 * l + 0.45 * 0.55 t ) )
        ( vec_push [u] px # u # i * 255.0 ( f_min 1.0 * l + 0.55 * 0.4 t ) )
        ( vec_push [u] px # u # i * 255.0 ( f_min 1.0 * l + 0.35 * 0.65 t ) )
        = k + k 1
    }
    ^ ( image_of m m 3 px )
}

@ main → i {
    : ~ Plan p ( plan_new ? > ( nurl_argv_count ) 2 ( nurl_str_to_int ( nurl_argv_get 2 ) ) 1 )
    : GpuKit kit ( gk_open_best )
    : i t0 ( monotonic_ns )
    : GkBuf h ( land_make kit p )
    ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_println ` ms` )
    : Waters w ( water_make kit h . p n ( plan_cell p ) . p rivers )
    ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_println ` ms with water` )
    ( nurl_print ( nurl_str_int ( vec_len [f] . w levels ) ) ) ( nurl_println ` lakes` )
    : ( Vec f32 ) v . w land
    : RowSpan s ( grid_span v 0.5 )
    ( nurl_println ( nurl_str_float . s lo ) ) ( nurl_println ( nurl_str_float . s at ) ) ( nurl_println ( nurl_str_float . s hi ) )
    : !v IoErr _w ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode ( shade v . w water . p n ( plan_cell p ) ) ) )
    ^ 0
}
