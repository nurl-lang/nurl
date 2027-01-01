// tests/spruce_draw.nu — spruces side by side.
//   spruce_draw <out.png> <game 0|1> <samples> then for each: years closed*100 comb*100 (-1: its own) seed
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `src/spruce.nu`

@ num i k → i { ^ ( nurl_str_to_int ( nurl_argv_get k ) ) }

@ main → i {
    : GpuKit kit ( gk_open_best )
    : ~ Scene sc ( scene_new `spruces` )
    : i soil ( scene_material sc ( material_new `soil` ( v3 0.075 0.085 0.035 ) 0.0 0.95 ) )
    : i _p ( scene_put sc `plane` ( mesh_at ( scene_mesh sc ( mesh_of_part `plane` ( shape_plane 900.0 900.0 1 ) soil ) ) ) ( v3_zero ) )
    : ~ f x 0.0
    : ~ f top 1.0
    : ~ i a 4
    ~ < + a 3 ( nurl_argv_count ) {
        : ~ Habitat h ( habitat_new )
        = . h rich 0.6
        : ~ SpruceWays w ( spruce_ways h # f ( num a ) / # f ( num + a 1 ) 100.0 ( num + a 3 ) )
        ? >= ( num + a 2 ) 0 { = . w comb / # f ( num + a 2 ) 100.0 } {}
        : SpruceTree p ( spruce_grow w )
        : Mesh m ( spruce_mesh p ( spruce_paint sc ) ? == ( num 2 ) 1 ( spruce_look_game ) ( spruce_look_near ) )
        : ~ i all 0
        ~ q . m parts { = all + all ( part_triangles q ) }
        : f high ( spruce_height p )
        ( nurl_print ( nurl_str_int # i * 100.0 high ) ) ( nurl_print ` cm, triangles ` ) ( nurl_println ( nurl_str_int all ) )
        : f wide * 0.24 + high 0.6
        = x + x wide
        : i _t ( scene_put sc `spruce` ( mesh_at ( scene_mesh sc m ) ) ( v3 x 0.0 0.0 ) )
        = x + x wide
        = top ( f_max top high )
        = a + a 4
    }
    : i cam ( scene_put sc `camera` ( camera_at ( scene_camera sc ( camera_new `camera` 0.5 ) ) ) ( v3_zero ) )
    : f dist ( f_max * 2.05 top * 1.12 x )
    ( scene_aim sc cam ( v3 * 0.5 x * 0.30 top dist ) ( v3 * 0.5 x * 0.48 top 0.0 ) )
    = . sc sky ( sky_physical ( v3 -0.6 0.75 0.7 ) 2.5 )
    : ~ Render r ?? ( render_new kit sc 1700 1000 ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cam ( num 3 ) ) {} { ^ 1 }
    : ~ Look l ( look_new )
    = . l exposure ( film_exposure r )
    ?? ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode ( film_image r l ) ) ) { T _ → {} F _ → { ^ 1 } }
    ^ 0
}
