// tests/speed.nu — how long a picture of a forest and of a ridge takes at 1920 × 1080.
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `src/worldgen.nu`

@ main → i {
    : GpuKit kit ( gk_open_best )
    : World w ( world_new kit ( plan_new 7 ) )
    : ~ i v 0
    ~ < v 3 {
        : View q ? == v 0 ( world_find_clearing w 3 ) ? == v 1 ( world_find_ridge w 0 ) ( world_find_lake w 0 )
        : ~ Scene sc ( scene_new `world` )
        ( world_ground_into sc kit w )
        : i cam ( scene_camera sc ( camera_new `cam` 0.75 ) )
        : ( Vec V3 ) way ( vec_new [V3] )
        ( vec_push [V3] way . q eye )
        : Census _c ( world_life_into sc kit w way ( wild_new ) )
        = . sc sky ( sky_physical ( v3 0.6 0.35 0.7 ) 1.5 )
        = . . . sc sky clouds cover 0.3
        = . . sc sky wind ( v2 4.0 1.0 )
        : i cn ( scene_put_as sc `cam` ( camera_at cam ) ( aff_look . q eye . q at ( v3 0.0 1.0 0.0 ) ) )
        : ~ Render r ?? ( render_new kit sc 1920 1080 ) { T x → x F _ → { ^ 1 } }
        ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 8 ) {} { ^ 1 }
        : i t0 ( monotonic_ns )
        ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 32 ) {} { ^ 1 }
        ( nurl_print ? == v 0 `forest: ` ? == v 1 `ridge: ` `lake: ` ) ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_println ` ms for 32 paths a pixel` )
        = v + v 1
    }
    ^ 0
}
