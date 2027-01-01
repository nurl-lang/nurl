// tests/floor_look.nu — the plants of the forest floor in rows of six, each a patch of nine.
//   floor_look <out.png> <year 0-100> [first] [count]
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `src/floor.nu`

@ num i k i none → i { ^ ? > ( nurl_argv_count ) k ( nurl_str_to_int ( nurl_argv_get k ) ) none }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Scene sc ( scene_new `floor` )
    : i soil ( scene_material sc ( material_new `soil` ( v3 0.055 0.050 0.030 ) 0.0 0.95 ) )
    : i _p ( scene_put sc `plane` ( mesh_at ( scene_mesh sc ( mesh_of_part `plane` ( shape_plane 60.0 60.0 1 ) soil ) ) ) ( v3_zero ) )
    : i first ( num 3 0 )
    : i many ( num 4 ( floor_kinds ) )
    : ~ i k 0
    ~ < k many {
        : FloorKind t ( floor_kind + first k )
        : FloorPaint c ( floor_paint sc t )
        : ~ i all 0
        : ~ i j 0
        ~ < j 9 {
            : Mesh m ( floor_mesh t c / # f ( num 2 0 ) 100.0 + * 10 k j )
            = all 0
            ~ p . m parts { = all + all ( part_triangles p ) }
            : i _i ( scene_put sc `plant` ( mesh_at ( scene_mesh sc m ) ) ( v3 + * 1.5 # f % k 6 * 0.38 # f % j 3 0.0 + * -1.7 # f / k 6 * 0.38 # f / j 3 ) )
            = j + j 1
        }
        ( nurl_print ( string_data . t name ) ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_int all ) )
        = k + k 1
    }
    : i rows / + many 5 6
    : i cam ( scene_put sc `camera` ( camera_at ( scene_camera sc ( camera_new `camera` 0.62 ) ) ) ( v3_zero ) )
    : f back * 1.7 # f - rows 1
    ( scene_aim sc cam ( v3 4.1 + 2.0 * 0.75 back 7.0 ) ( v3 4.1 0.1 * -0.42 back ) )
    = . sc sky ( sky_physical ( v3 -0.6 0.75 0.7 ) 2.5 )
    : ~ Render r ?? ( render_new kit sc 1800 1000 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cam 96 ) {} { ^ 1 }
    : ~ Look l ( look_new )
    = . l exposure ( film_exposure r )
    ?? ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode ( film_image r l ) ) ) { T _ → {} F _ → { ^ 1 } }
    ^ 0
}
