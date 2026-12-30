// tests/look.nu — pictures of a world, to look at.
//   look <prefix> <seed> <view> <k> <sun> <height> [<view> <k> <sun> <height> …]
// A view is lake, ridge, river or clearing, the k-th best of them; the sun stands so many degrees
// to the right of where one looks, and so high. PATHS is how many paths a pixel (64).
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `src/worldgen.nu`

@ arg i k s none → s { ^ ? > ( nurl_argv_count ) k ( nurl_argv_get k ) none }

@ said i t0 s what → v { ( nurl_eprint ( nurl_str_int / - ( monotonic_ns ) t0 1000000 ) ) ( nurl_eprint ` ms: ` ) ( nurl_eprintln what ) }

@ main → i {
    : i t0 ( monotonic_ns )
    : GpuKit kit ( gk_open_best )
    : ~ Plan p ( plan_new ( nurl_str_to_int ( arg 2 `1` ) ) )
    // AUTUMN: percent
    : s leaves ( getenv `AUTUMN` )
    ? != 0 ( nurl_str_len leaves ) { = . p autumn * 0.01 # f ( nurl_str_to_int leaves ) } {}
    : World w ( world_new kit p )
    ( said t0 `world` )
    : ~ i at 3
    ~ < at ( nurl_argv_count ) {
        : s kind ( arg at `lake` )
        : i k ( nurl_str_to_int ( arg + at 1 `0` ) )
        : View v ? != 0 ( nurl_str_eq kind `ridge` ) ( world_find_ridge w k ) ? != 0 ( nurl_str_eq kind `river` ) ( world_find_river w k ) ? != 0 ( nurl_str_eq kind `clearing` ) ( world_find_clearing w k ) ( world_find_lake w k )
        : V3 d ( v3_unit ( v3_sub . v at . v eye ) )
        : f az + ( float_atan2 . d x - 0.0 . d z ) * 0.0174532925 # f ( nurl_str_to_int ( arg + at 2 `70` ) )
        : f el * 0.0174532925 # f ( nurl_str_to_int ( arg + at 3 `22` ) )
        : ~ Scene sc ( scene_new `world` )
        ( world_ground_into sc kit w )
        : i cam ( scene_camera sc ( camera_new `cam` 0.75 ) )
        : ( Vec V3 ) way ( vec_new [V3] )
        ( vec_push [V3] way . v eye )
        : ~ Flock fl ( flock_new k 40 ( v3_add . v eye ( v3_add ( v3_scale ( v3_unit ( v3_sub . v at . v eye ) ) 90.0 ) ( v3 0.0 28.0 0.0 ) ) ) )
        : ~ i fs 0
        ~ < fs 60 { ( flock_step fl w 0.05 ) = fs + fs 1 }
        ( flock_into sc fl )
        : Census c ( world_life_into sc kit w way ( wild_new ) )
        ( nurl_eprint ( nurl_str_int . c trees ) ) ( nurl_eprint ` trees, near ` ) ( nurl_eprint ( nurl_str_int . c near_trees ) ) ( nurl_eprint `, low ` ) ( nurl_eprint ( nurl_str_int . c low ) ) ( nurl_eprint `, large ` ) ( nurl_eprintln ( nurl_str_int . c large ) )
        ( said t0 `scene` )
        = . sc sky ( sky_physical ( v3 * ( float_sin az ) ( float_cos el ) ( float_sin el ) - 0.0 * ( float_cos az ) ( float_cos el ) ) 1.3 )
        = . . . sc sky clouds cover 0.3
        // WIND: m/s, WHEN: the moment
        : s wn ( getenv `WIND` )
        ? != 0 ( nurl_str_len wn ) { = . . sc sky wind ( v2 # f ( nurl_str_to_int wn ) 2.0 ) } {}
        : s wt ( getenv `WHEN` )
        ? != 0 ( nurl_str_len wt ) { = . . sc sky wind_time # f ( nurl_str_to_int wt ) } {}
        : i cn ( scene_put_as sc `cam` ( camera_at cam ) ( aff_look . v eye . v at ( v3 0.0 1.0 0.0 ) ) )
        : ~ Render r ?? ( render_new kit sc 960 540 ) { T x → x F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
        ( said t0 `baked` )
        ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 64 ) {} { ^ 1 }
        : ~ Look l ( look_new )
        = . l exposure ( film_exposure r )
        : String out ( string_from ( arg 1 `look` ) )
        ( string_push_str out kind ) ( string_push_str out ( nurl_str_int k ) ) ( string_push_str out `.png` )
        : !v IoErr _w ( write_file_bytes ( string_data out ) ( png_encode ( film_image r l ) ) )
        ( said t0 ( string_data out ) )
        = at + at 4
    }
    ^ 0
}
