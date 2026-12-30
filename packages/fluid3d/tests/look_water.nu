// fluid3d/tests/look_water.nu — a dam breaks over a rock, with spray and foam, drawn by
// pathtrace.
//
//   look_water out/prefix [cell] [last frame] [every] [paths]

$ `stdlib/std/time.nu`
$ `src/surface.nu`
$ `src/foam.nu`
$ `tests/shot.nu`

@ arg i k f d → f { ^ ?? ( float_parse ( nurl_argv_get k ) ) { T x → x F _e → d } }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : f cell ( arg 2 0.0125 )
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 2.4 1.4 1.2 ) cell 6000000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 0.35 0.4 0.61 ) ( aff_move ( v3 0.35 0.4 0.6 ) ) )
    // (and shallow water lies there)
    : i _c ( obstacles_box pool ( v3 1.3 0.08 0.61 ) ( aff_move ( v3 1.2 0.08 0.6 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    : ~ Obstacles o ( obstacles_new )
    : V3 rock ( v3 1.5 0.12 0.62 )
    : i _r ( obstacles_ball o rock 0.2 )
    : b _o ( liquid_obstacles l o )
    : ~ Foam fo ( foam_new kit 2000000 )
    : ~ i k 1
    : i last # i ( arg 3 72.0 )
    ( nurl_println ( nurl_str_int . l n ) )
    ~ <= k last {
        : i t0 ( monotonic_ns )
        ? ( liquid_step l / 1.0 24.0 ) {} { ( nurl_println `failed` ) ^ 1 }
        : i t1 ( monotonic_ns )
        ? ( foam_step fo l / 1.0 24.0 ) {} { ( nurl_println `failed` ) ^ 1 }
        ? == 0 % k # i ( arg 4 12.0 ) {
            ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` liquid us ` ) ( nurl_print ( nurl_str_int / - t1 t0 1000 ) ) ( nurl_print ` foam ` ) ( nurl_print ( nurl_str_int . fo n ) ) ( nurl_print ` us ` ) ( nurl_println ( nurl_str_int / - ( monotonic_ns ) t1 1000 ) )
            : ~ Scene sc ( scene_new `tank` )
            : i wm ( scene_material sc ( material_glass `water` ( v3 0.55 0.85 0.9 ) 0.0 ) )
            : i mw ( scene_mesh sc ( mesh_of_part `water` ( liquid_surface l 2 ) wm ) )
            : i _w ( scene_put sc `water` ( mesh_at mw ) ( v3_zero ) )
            : i fm ( scene_material sc ( material_new `floor` ( v3 0.5 0.42 0.33 ) 0.0 0.8 ) )
            : i mf ( scene_mesh sc ( mesh_of_part `floor` ( shape_plane 12.0 12.0 1 ) fm ) )
            : i _g ( scene_put sc `floor` ( mesh_at mf ) ( v3 1.0 -0.005 0.0 ) )
            : i rm ( scene_material sc ( material_new `rock` ( v3 0.35 0.33 0.3 ) 0.0 0.6 ) )
            : i mr ( scene_mesh sc ( mesh_of_part `rock` ( shape_sphere 0.197 64 ) rm ) )
            : i _r2 ( scene_put sc `rock` ( mesh_at mr ) rock )
            : i white ( scene_material sc ( material_new `foam` ( v3 0.92 0.94 0.95 ) 0.0 0.6 ) )
            : i mb ( scene_mesh sc ( mesh_of_part `bead` ( shape_ico 1.0 1 ) white ) )
            : i md ( scene_mesh sc ( mesh_of_part `drop` ( shape_ico 1.0 1 ) wm ) )
            : i _s1 ( scene_scatter sc ( foam_scatter fo @ Froth { Spray } mb 0.0016 ) )
            : i _s2 ( scene_scatter sc ( foam_scatter fo @ Froth { Lather } mb 0.002 ) )
            : i _s3 ( scene_scatter sc ( foam_scatter fo @ Froth { Bubble } mb 0.0012 ) )
            = . sc sky ( sky_physical ( v3 -0.6 0.7 0.35 ) 2.0 )
            : b _s ( shot kit sc ( v3 1.9 1.1 3.0 ) ( v3 1.2 0.3 0.6 ) 0.6 1280 720 # i ( arg 5 128.0 ) -99.0 ( nurl_str_cat ( nurl_str_cat ( nurl_argv_get 1 ) ( nurl_str_int k ) ) `.png` ) )
        } {}
        = k + k 1
    }
    ^ 0
}
