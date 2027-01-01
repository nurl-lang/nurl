// tests/look.nu — the species side by side, each grown at a site that suits it.
//   look <out.png> <first> <count> <years> <light 0-100> <year 0-100>
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `src/grow.nu`

@ num i k i none → i { ^ ? > ( nurl_argv_count ) k ( nurl_str_to_int ( nurl_argv_get k ) ) none }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Scene sc ( scene_new `row` )
    : i soil ( scene_material sc ( material_new `soil` ( v3 0.07 0.085 0.035 ) 0.0 0.95 ) )
    : i _p ( scene_put sc `plane` ( mesh_at ( scene_mesh sc ( mesh_of_part `plane` ( shape_plane 600.0 600.0 1 ) soil ) ) ) ( v3_zero ) )
    : i first ( num 2 0 )
    : i many ( num 3 4 )
    : ~ f x 0.0
    : ~ f top 2.0
    : ~ i k 0
    ~ < k many {
        : TreeKind sp ( tree_species + first k )
        : ~ Habitat at ( habitat_new )
        = . at rich * 0.5 + ( f_max 0.0 . sp rich0 ) . sp rich1
        = . at wet * 0.5 + . sp wet0 . sp wet1
        = . at light / # f ( num 5 30 ) 100.0
        = . at year / # f ( num 6 0 ) 100.0
        : Grown g ( tree_raised sp at ? > ( num 4 0 ) 0 # f ( num 4 0 ) * 0.6 . sp life + 5 k )
        ( nurl_print ( string_data . sp name ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int # i * 100.0 . g high ) ) ( nurl_print ` cm, twigs ` ) ( nurl_println ( nurl_str_int ( vec_len [Twig] . g twigs ) ) )
        : i m ( scene_mesh sc ( tree_mesh_of g ( tree_paint sc sp ) ( num 7 60000 ) 0.004 + 5 k ) )
        = x + x + 1.0 . g reach
        : i _t ( scene_put sc `tree` ( mesh_at m ) ( v3 x 0.0 0.0 ) )
        = x + x + 1.0 . g reach
        = top ( f_max top . g high )
        = k + k 1
    }
    : i cam ( scene_put sc `camera` ( camera_at ( scene_camera sc ( camera_new `camera` 0.5 ) ) ) ( v3_zero ) )
    : f dist ( f_max * 2.1 top * 1.12 x )
    ( scene_aim sc cam ( v3 * 0.5 x * 0.30 top dist ) ( v3 * 0.5 x * 0.47 top 0.0 ) )
    = . sc sky ( sky_physical ( v3 -0.6 0.75 0.7 ) 2.5 )
    : ~ Render r ?? ( render_new kit sc 1600 900 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cam 96 ) {} { ^ 1 }
    : ~ Look l ( look_new )
    = . l exposure ( film_exposure r )
    ?? ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode ( film_image r l ) ) ) { T _ → {} F _ → { ^ 1 } }
    ^ 0
}
