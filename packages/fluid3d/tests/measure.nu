// fluid3d/tests/measure.nu — the package's numbers on a graphics card: a plume against
// its known rise, a falling column against Martin and Moyce, speeds and memory.
//
//   ./measure            all of it
//   ./measure plume      one of: plume, dam, rest, smoke, liquid, small (for the CPU backend)

$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/float.nu`
$ `src/fluid3d.nu`

@ say s name f x → v { ( nurl_print name ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_float x ) ) ( nurl_print `  ` ) }

@ line → v { ( nurl_println `` ) }

// A small source of slightly warm air: the front's height to the power 4/3 grows by
// 4/3 · 0.61 · 4.7 · B^⅓ a second once it is a plume, for a middle speed of 4.7·(B/z)^⅓ (Rouse, Yih and
// Humphreys 1952; List 1982) and a cap that goes 0.61 times as fast (Turner 1962).
@ plume GpuKit kit i per → v {
    : f cell / 1.0 # f per
    : ~ Smoke s ( smoke_new kit ( v3 -1.0 0.0 -1.0 ) ( v3 2.0 4.0 2.0 ) cell )
    : ~ Puff p ( puff_new ( v3 0.0 0.08 0.0 ) 0.08 )
    = . p heat 40.0
    = . p ragged 0.4
    : i _p ( smoke_puff s p )
    = . s weight 0.0
    = . s fade 0.0
    = . s cool 0.0
    = . s glowing 0.0
    = . s curl 0.0
    : ~ f was 0.0
    : ~ f from 0.0
    : ~ f sum 0.0
    : ~ i k 1
    ~ <= k 90 {
        : b _s ( smoke_step s 0.05 )
        ? == 0 % k 15 {
            : f t * 0.05 # f k
            : SmokeTotals a ( smoke_totals s )
            : f b * / 9.81 . s air / . a heat t
            : Volume v ( smoke_volume s `v` )
            // the highest layer that has a hundredth of the source's smoke somewhere
            : ~ i top - . v ny 1
            : ~ b found F
            ~ & ! found > top 0 {
                : ~ i z 0
                ~ & ! found < z . v nz {
                    : ~ i x 0
                    ~ < x . v nx { ? > # f ( vec_at [f32] . v density + x * . v nx + top * . v ny z ) 0.05 { = found T } {} = x + x 1 }
                    = z + z 1
                }
                ? found {} { = top - top 1 }
            }
            : f h * cell # f top
            : f now ( float_pow h 1.3333333333333333 )
            : f rate / - now was 0.75
            : f want * 3.823 ( float_cbrt b )
            ? > t 1.6 { = sum + sum - now was = from + from * 0.75 want } {}
            = was now
            ( say `t` t ) ( say `buoyancy (m⁴/s³)` b ) ( say `front (m)` h ) ( say `rate` rate ) ( say `known` want ) ( say `ratio` / rate want ) ( line )
        } {}
        = k + k 1
    }
    ( say `cells a metre` # f per ) ( say `rate over the known one, from 1.5 s to 4.5 s` / sum from ) ( line )
}

@ dam GpuKit kit f per → v {
    : f a 0.2
    : f cell / a per
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 * 8.0 a * 3.0 a * 8.0 cell ) cell 4000000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 * 0.5 a a 1.0 ) ( aff_move ( v3 * 0.5 a a 0.0 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    : ( Vec f ) t ( vec_new [f] )
    : ( Vec f ) z ( vec_new [f] )
    : ( @ v f f ) row \ f x f y → v { ( vec_push [f] t x ) ( vec_push [f] z y ) }
    ( row 0.84 1.22 ) ( row 1.43 1.67 ) ( row 1.98 2.33 ) ( row 2.51 3.0 ) ( row 3.11 3.89 )
    : LiquidTotals t0 ( liquid_totals l )
    : ~ f now 0.0
    : f unit ( float_sqrt / a 19.62 )
    : ~ i k 0
    ~ < k ( vec_len [f] t ) {
        : b _s ( liquid_step l * unit - ( vec_at [f] t k ) now )
        = now ( vec_at [f] t k )
        // the last column of cells that is a quarter full on the floor
        : ( Vec f32 ) at ( fl_download kit . l a * 4 . l n )
        : ( Vec i ) hist ( vec_zeroed [i] . l nx )
        : ~ i q 0
        ~ < q . l n { : i c # i ( vec_at [f32] at * 4 q ) ( vec_put [i] hist c + 1 ( vec_at [i] hist c ) ) = q + q 1 }
        : ~ i c - . l nx 1
        ~ & > c 0 < ( vec_at [i] hist c ) * 2 . l nz { = c - c 1 }
        : LiquidTotals e ( liquid_totals l )
        ( say `T` now ) ( say `front / width` / * cell # f + c 1 a ) ( say `measured` ( vec_at [f] z k ) ) ( say `energy left` / + . e kinetic . e potential . t0 potential ) ( line )
        = k + k 1
    }
}

// A quarter of a tank full on one side, until it lies level.
@ rest GpuKit kit → v {
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 0.96 0.96 0.48 ) 0.01 1200000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 0.24 0.36 1.0 ) ( aff_move ( v3 0.24 0.36 0.0 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    : i n . l n
    : ~ i k 1
    ~ <= k 12 {
        : ~ i q 0
        ~ < q 24 { : b _s ( liquid_step l / 1.0 24.0 ) = q + q 1 }
        ? | <= k 3 == 0 % k 3 {
            : LiquidTotals t ( liquid_totals l )
            : f level / . t volume * 0.96 0.48
            ( say `after (s)` # f k ) ( say `mean height over the level's` / / * 2.0 . t potential * * 1000.0 . t volume 9.81 level ) ( say `speed (m/s)` ( float_sqrt / . t kinetic * 500.0 . t volume ) ) ( say `lost` # f - n . l n )
            ( say `volume of the skin` / ( __inside ( liquid_surface l 2 ) ) . t volume ) ( line )
        } {}
        = k + k 1
    }
}

@ __inside Part p → f {
    : ~ f vol 0.0
    : ~ i q 0
    ~ < q ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 q ) )
        : V3 b ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 q 1 ) )
        : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 q 2 ) )
        = vol + vol / ( v3_dot a ( v3_cross b c ) ) 6.0
        = q + q 1
    }
    ^ vol
}

@ smoke_speeds GpuKit kit i n → v {
    : i before ( gk_mem_free kit )
    : ~ Smoke s ( smoke_new kit ( v3 -1.0 0.0 -1.0 ) ( v3 2.0 2.0 2.0 ) / 2.0 # f n )
    : i _p ( smoke_puff s ( puff_new ( v3 0.0 0.2 0.0 ) 0.2 ) )
    : ~ i k 0
    ~ < k 20 { : b _s ( smoke_step s / 1.0 24.0 ) = k + k 1 }
    : i s0 . s steps
    : i t0 ( monotonic_ns )
    ~ < k 30 { : b _s ( smoke_step s / 1.0 24.0 ) = k + k 1 }
    ( say `smoke` # f n )
    ( say `ms a step` / # f - ( monotonic_ns ) t0 * 1.0e6 # f - . s steps s0 )
    ( say `steps a frame` / # f - . s steps s0 10.0 )
    ( say `rounds of the solver` # f . . s pr took )
    ( say `divergence (1/s)` ( smoke_divergence s ) )
    ( say `speed (m/s)` ( smoke_speed s ) )
    ( say `memory (MB)` / # f - before ( gk_mem_free kit ) 1048576.0 )
    ( line )
}

@ liquid_speeds GpuKit kit f per f high i most → v {
    : i before ( gk_mem_free kit )
    : f cell / 1.0 per
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 2.0 1.0 1.0 ) cell most )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 0.25 high 0.51 ) ( aff_move ( v3 0.25 high 0.5 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    : ~ i k 0
    ~ < k 12 { : b _s ( liquid_step l / 1.0 24.0 ) = k + k 1 }
    : i s0 . l steps
    : i t0 ( monotonic_ns )
    ~ < k 18 { : b _s ( liquid_step l / 1.0 24.0 ) = k + k 1 }
    ( say `particles` # f . l n )
    ( say `ms a step` / # f - ( monotonic_ns ) t0 * 1.0e6 # f - . l steps s0 )
    ( say `steps a frame` / # f - . l steps s0 6.0 )
    ( say `rounds of the solver` # f . . l pr took )
    ( say `memory (MB)` / # f - before ( gk_mem_free kit ) 1048576.0 )
    : Part warm ( liquid_surface l 2 )
    : i t1 ( monotonic_ns )
    : Part skin ( liquid_surface l 2 )
    ( say `skin (ms)` / # f - ( monotonic_ns ) t1 1.0e6 )
    ( say `triangles` # f ( part_triangles skin ) )
    ( line )
}

@ wanted s name → b { ^ | < ( nurl_argv_count ) 2 != 0 ( nurl_str_eq ( nurl_argv_get 1 ) name ) }

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ^ 77 }
    ( nurl_println ( gk_device_name kit ) )
    ( gk_pool F )
    ? ( wanted `plume` ) { ( plume kit 32 ) ( plume kit 64 ) } {}
    ? ( wanted `dam` ) { ( dam kit 20.0 ) ( dam kit 40.0 ) } {}
    ? ( wanted `rest` ) { ( rest kit ) } {}
    ? ( wanted `smoke` ) { ( smoke_speeds kit 128 ) ( smoke_speeds kit 256 ) } {}
    ? ( wanted `liquid` ) { ( liquid_speeds kit 128.0 0.25 1200000 ) ( liquid_speeds kit 200.0 0.25 4200000 ) } {}
    ? & > ( nurl_argv_count ) 1 ( wanted `small` ) { ( smoke_speeds kit 64 ) ( liquid_speeds kit 64.0 0.2 140000 ) } {}
    ^ 0
}
