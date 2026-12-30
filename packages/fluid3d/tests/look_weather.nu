// fluid3d/tests/look_weather.nu — snow, rain, leaves or pollen over a hill, drawn by
// pathtrace.
//
//   look_weather out/prefix 0|1|2|3 [how many] [wind] [last frame]

$ `stdlib/std/time.nu`
$ `src/particles.nu`
$ `tests/shot.nu`

@ arg i k f d → f { ^ ?? ( float_parse ( nurl_argv_get k ) ) { T x → x F _e → d } }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : i what # i ( arg 2 0.0 )
    : i n # i ( arg 3 200000.0 )
    : V3 from ( v3 -8.0 -0.5 -14.0 )
    : V3 size ( v3 16.0 9.0 20.0 )
    : ~ Drift d ?? what { 0 → ( drift_snow kit n from size ) 1 → ( drift_rain kit n from size ) 2 → ( drift_leaves kit n from size ) _ → ( drift_pollen kit n from size ) }
    = . d wind ( v3 ( arg 4 2.0 ) 0.0 0.5 )
    : ~ Ground g ( ground_new `hill` 129 129 0.25 )
    : ~ i k 0
    ~ < k * 129 129 { ( vec_put [f32] . g height k # f32 * 0.5 ( fbm3 3 ( v3 * 0.04 # f % k 129 0.5 * 0.04 # f / k 129 ) 4 2.0 0.5 ) ) = k + k 1 }
    : ~ Obstacles o ( obstacles_new )
    ( obstacles_land o g )
    : V3 rock ( v3 0.8 0.3 -1.0 )
    : i _r ( obstacles_ball o rock 0.7 )
    : b _o ( drift_obstacles d o )
    = k 1
    : i last # i ( arg 5 96.0 )
    ~ <= k last {
        ? ( drift_step d / 1.0 24.0 ) {} { ( nurl_println `failed` ) ^ 1 }
        ? == 0 % k 48 {
            : b _y ( gk_sync kit )
            : i t0 ( monotonic_ns )
            : b _t ( drift_step d / 1.0 24.0 )
            ( nurl_print `step us ` ) ( nurl_println ( nurl_str_int / - ( monotonic_ns ) t0 1000 ) )
            : ~ Scene sc ( scene_new `air` )
            : i gm ( scene_material sc ( material_new `land` ?? what { 0 → ( v3 0.8 0.83 0.88 ) _ → ( v3 0.1 0.1 0.05 ) } 0.0 0.8 ) )
            : ~ Ground g2 ( mem_dup g )
            ( vec_push [i] . g2 layers gm )
            : i _g ( scene_ground sc g2 )
            : i rm ( scene_material sc ( material_new `rock` ( v3 0.25 0.23 0.2 ) 0.0 0.7 ) )
            : i mr ( scene_mesh sc ( mesh_of_part `rock` ( shape_sphere 0.7 64 ) rm ) )
            : i _r2 ( scene_put sc `rock` ( mesh_at mr ) rock )
            : ~ Material fm ?? what { 0 → ( material_new `flake` ( v3 0.95 0.96 1.0 ) 0.0 0.5 ) 1 → ( material_glass `drop` ( v3_all 1.0 ) 0.0 ) 2 → ( material_new `leaf` ( v3 0.6 0.25 0.05 ) 0.0 0.6 ) _ → ( material_new `pollen` ( v3 0.9 0.85 0.5 ) 0.0 0.6 ) }
            = . fm two_sided T
            : i wm ( scene_material sc fm )
            : Part shape ?? what { 0 → ( shape_plane 1.0 1.0 1 ) 1 → ( shape_ico 0.5 1 ) 2 → ( shape_plane 0.6 1.0 1 ) _ → ( shape_ico 0.5 1 ) }
            : i mb ( scene_mesh sc ( mesh_of_part `flake` shape wm ) )
            : i _s ( scene_scatter sc ( drift_scatter d mb / 1.0 48.0 0.0 1.0e9 ) )
            = . sc sky ( sky_physical ( v3 -0.6 0.35 -0.6 ) 4.0 )
            ? == what 0 { = . sc sky ( sky_color ( v3 0.12 0.14 0.18 ) ) } {}
            : b _q ( shot kit sc ( v3 0.0 1.6 5.0 ) ( v3 0.2 1.0 -2.0 ) 0.8 1280 720 96 -99.0 ( nurl_str_cat ( nurl_str_cat ( nurl_argv_get 1 ) ( nurl_str_int k ) ) `.png` ) )
        } {}
        = k + k 1
    }
    ^ 0
}
