// tests/tree_look.nu — one tree at each of its levels, side by side, or its limbs.
//   tree_look <out.png> <spruce|pine|birch> [height] [distance] [eye height] [look height]
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `deps/image/src/image.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `deps/flora/src/tree.nu`

@ arg i k s none → s { ^ ? > ( nurl_argv_count ) k ( nurl_argv_get k ) none }

@ num i k s none → f { ^ / # f ( nurl_str_to_int ( arg k none ) ) 100.0 }

@ main → i {
    : s name ( arg 2 `spruce` )
    : Species sp ? != 0 ( nurl_str_eq name `pine` ) @ Species { Pine } ? != 0 ( nurl_str_eq name `birch` ) @ Species { Birch } @ Species { Spruce }
    : f h ( num 3 `1500` )
    : f dist ( num 4 `2200` )
    : GpuKit kit ( gk_open_best )
    : ~ Scene sc ( scene_new `tree` )
    : i soil ( scene_material sc ( material_new `soil` ( v3 0.06 0.065 0.03 ) 0.0 0.95 ) )
    : i pm ( scene_mesh sc ( mesh_of_part `plane` ( shape_plane 400.0 400.0 1 ) soil ) )
    : i _p ( scene_put sc `plane` ( mesh_at pm ) ( v3_zero ) )
    : TreeMats tm ( tree_materials sc sp ( num 7 `0` ) 1 )
    : i first ( limb_meshes sc sp tm 1 )
    : Growth g ( growth_new sp h 3 )
    : i tr ( scene_mesh sc ( trunk_mesh g tm 3 ) )
    : i _t ( scene_put sc `trunk` ( mesh_at tr ) ( v3_zero ) )
    : ~ i needles 0
    ~ b . g limbs {
        : i me + first . b kind
        ~ pt . ( vec_at [Mesh] . sc meshes me ) parts { = needles + needles ( part_triangles pt ) }
        : ~ Scatter s ( scatter_new `limb` me )
        ( scatter_push s . b at )
        : i _s ( scene_scatter sc s )
    }
    ( nurl_print ( nurl_str_int needles ) ) ( nurl_print ` near, limbs ` ) ( nurl_println ( nurl_str_int ( vec_len [Limb] . g limbs ) ) )
    : ~ i fine 1
    ~ < fine 3 {
        : Mesh m ( tree_mesh g tm fine 3 )
        : ~ i t 0
        ~ pt . m parts { = t + t ( part_triangles pt ) }
        ( nurl_println ( nurl_str_int t ) )
        : i id ( scene_mesh sc m )
        : i _m ( scene_put sc `m` ( mesh_at id ) ( v3 * # f fine * 0.5 h 0.0 0.0 ) )
        = fine + fine 1
    }
    = . sc sky ( sky_physical ( v3 -0.6 0.55 0.55 ) 1.3 )
    : i cam ( scene_camera sc ( camera_new `cam` 0.7 ) )
    : f cx ? > dist * 0.8 h * 0.5 h 0.0
    : i cn ( scene_put_as sc `cam` ( camera_at cam ) ( aff_look ( v3 cx ( num 5 `170` ) dist ) ( v3 cx ( num 6 `800` ) 0.0 ) ( v3 0.0 1.0 0.0 ) ) )
    : ~ Render r ?? ( render_new kit sc 960 540 ) { T x → x F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) cn 64 ) {} { ^ 1 }
    : ~ Look l ( look_new )
    = . l exposure ( film_exposure r )
    : !v IoErr _w ( write_file_bytes ( nurl_argv_get 1 ) ( png_encode ( film_image r l ) ) )
    ^ 0
}
