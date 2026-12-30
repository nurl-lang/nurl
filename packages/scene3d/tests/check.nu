// tests/check.nu — shapes are closed and face outwards, a pose is what the
// keys say, skins and morphs bend, polygons are cut without loss.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `src/scene3d.nu`

: ~ i g_fail 0

@ ok s what b good → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

@ near f a f b f eps → b { ^ < ( float_abs - a b ) eps }

@ near3 V3 a V3 b f eps → b { ^ < ( v3_dist a b ) eps }

// Six times the volume inside a closed surface that faces outwards.
@ volume Part p → f {
    : ~ f v 0.0
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
        : V3 b ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) )
        : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) )
        = v + v ( v3_dot a ( v3_cross b c ) )
        = t + t 1
    }
    ^ / v 6.0
}

// Each edge is run through once in each direction.
@ closed Part p → b {
    : ( Vec i ) rep ( part_same_places p )
    : ~ ( HashMap i i ) n ( map_new [i i] )
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : ~ i k 0
        ~ < k 3 {
            : i a ( vec_at [i] rep # i ( vec_at [u32] . p idx + * 3 t k ) )
            : i b ( vec_at [i] rep # i ( vec_at [u32] . p idx + * 3 t % + k 1 3 ) )
            : i key ? < a b + << a 32 b + << b 32 a
            : i d ? < a b 1 -1
            : i had ?? ( map_get [i i] n key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → v F → 0 }
            : ?i _o ( map_set [i i] n key + had d \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
            = k + k 1
        }
        = t + t 1
    }
    : ~ b good T
    ( map_each [i i] n \ i _k i v → v { ? != v 0 { = good F } {} } )
    ^ good
}

@ faces_out Part p → b {
    : ~ i t 0
    ~ < t ( part_triangles p ) {
        : i ia # i ( vec_at [u32] . p idx * 3 t )
        : i ib # i ( vec_at [u32] . p idx + * 3 t 1 )
        : i ic # i ( vec_at [u32] . p idx + * 3 t 2 )
        : V3 a ( at3 . p pos ia )
        : V3 fn ( v3_cross ( v3_sub ( at3 . p pos ib ) a ) ( v3_sub ( at3 . p pos ic ) a ) )
        : V3 n ( v3_add ( at3 . p nrm ia ) ( v3_add ( at3 . p nrm ib ) ( at3 . p nrm ic ) ) )
        ? < ( v3_dot fn n ) 0.0 { ^ F } {}
        = t + t 1
    }
    ^ T
}

@ solid s name Part p f vol f eps → v {
    : ~ String s0 ( string_from name )
    ( string_push_str s0 `: closed, faces outwards, volume` )
    : f v ( volume p )
    : b good & & ( closed p ) ( faces_out p ) ( near v vol eps )
    ? good {} { ( string_push_str s0 ` ` ) ( string_push_float s0 v ) ( string_push_str s0 ? ( closed p ) `` ` open` ) ( string_push_str s0 ? ( faces_out p ) `` ` inside out` ) }
    ( ok ( string_data s0 ) good )
}

@ shapes → v {
    ( solid `sphere` ( shape_sphere 1.0 96 ) 4.18879 0.02 )
    ( solid `ico` ( shape_ico 1.0 4 ) 4.18879 0.02 )
    ( solid `box` ( shape_box ( v3 1.0 2.0 3.0 ) ) 6.0 1.0e-6 )
    ( solid `cylinder` ( shape_cylinder 1.0 2.0 128 ) 6.28318 0.01 )
    ( solid `cone` ( shape_cone 1.0 0.0 3.0 128 ) 3.14159 0.01 )
    ( solid `torus` ( shape_torus 2.0 0.5 128 64 ) 9.8696 0.05 )
    : Part pl ( shape_plane 2.0 2.0 4 )
    ( ok `a plane faces up` & ( faces_out pl ) ( near3 ( at3 . pl nrm 3 ) ( v3 0.0 1.0 0.0 ) 1.0e-6 ) )
    : ( Vec V3 ) line ( vec_new [V3] )
    : ~ i k 0
    ~ < k 20 { : f a / # f k 6.0 ( vec_push [V3] line ( v3 ( float_cos a ) a ( float_sin a ) ) ) = k + k 1 }
    : Part tube ( shape_tube line \ i j → f { ^ 0.1 } 12 )
    ( ok `a tube faces outwards` ( faces_out tube ) )
    : ( Vec V2 ) vase ( vec_new [V2] )
    ( vec_push [V2] vase ( v2 0.5 0.0 ) ) ( vec_push [V2] vase ( v2 1.0 1.0 ) ) ( vec_push [V2] vase ( v2 0.3 2.0 ) )
    ( ok `a turned line faces outwards` ( faces_out ( shape_lathe vase 24 ) ) )
    : ~ Part tn ( shape_sphere 1.0 48 )
    ( part_make_tangents tn )
    : ~ b along T
    = k 60
    ~ < k ( part_vertices tn ) {
        : V3 n ( at3 . tn nrm k )
        : V3 t ( v3 # f ( vec_at [f32] . tn tan * 4 k ) # f ( vec_at [f32] . tn tan + * 4 k 1 ) # f ( vec_at [f32] . tn tan + * 4 k 2 ) )
        : f y . n y
        ? < ( float_abs y ) 0.98 { ? & ( near ( v3_dot n t ) 0.0 1.0e-5 ) > ( v3_dot t ( v3_cross ( v3 0.0 1.0 0.0 ) n ) ) 0.0 {} { = along F } } {}
        = k + k 1
    }
    ( ok `tangents run along u` along )
    : Part flat ( part_flat ( shape_box ( v3_all 2.0 ) ) )
    ( ok `flat: three vertices a face` & == ( part_vertices flat ) 36 ( near ( volume flat ) 8.0 1.0e-6 ) )
}

@ area_of ( Vec V3 ) line ( Vec i ) tris → f {
    : ~ f a 0.0
    : ~ i k 0
    ~ < + k 2 ( vec_len [i] tris ) {
        : V3 p ( vec_at [V3] line ( vec_at [i] tris k ) )
        : V3 q ( vec_at [V3] line ( vec_at [i] tris + k 1 ) )
        : V3 r ( vec_at [V3] line ( vec_at [i] tris + k 2 ) )
        = a + a * 0.5 . ( v3_cross ( v3_sub q p ) ( v3_sub r p ) ) z
        = k + k 3
    }
    ^ a
}

@ polygons → v {
    // a star: every other corner turns inwards
    : ( Vec V3 ) star ( vec_new [V3] )
    : ~ i k 0
    ~ < k 10 {
        : f a * # f k 0.6283185307179586
        : f r ? == % k 2 0 2.0 0.7
        ( vec_push [V3] star ( v3 * r ( float_cos a ) * r ( float_sin a ) 0.0 ) )
        = k + k 1
    }
    : ( Vec i ) t ( polygon_triangles star )
    // ten triangles from the middle: r1·r2·sin(36°)/2 each
    ( ok `a star, cut in eight` & == ( vec_len [i] t ) 24 ( near ( area_of star t ) * 5.0 * 1.4 0.5877852522924731 1.0e-9 ) )
    // a square with a square hole, its rim joined to the outside: 16 - 4
    : [f xs [f | 0.0 4.0 4.0 0.0 0.0 1.0 1.0 3.0 3.0 1.0]
    : [f ys [f | 0.0 0.0 4.0 4.0 0.0 1.0 3.0 3.0 1.0 1.0]
    : ( Vec V3 ) ring ( vec_new [V3] )
    = k 0
    ~ < k 10 { ( vec_push [V3] ring ( v3 . xs k . ys k 0.0 ) ) = k + k 1 }
    ( ok `a polygon that touches itself` ( near ( area_of ring ( polygon_triangles ring ) ) 12.0 1.0e-9 ) )
    : ( Vec V3 ) dup ( vec_new [V3] )
    = k 0
    ~ < k 7 { ( vec_push [V3] dup ( v3_all 1.0 ) ) = k + k 1 }
    ( ok `a polygon without area ends` == ( vec_len [i] ( polygon_triangles dup ) ) 15 )
}

@ poses → v {
    : ~ Scene sc ( scene_new `arm` )
    : i mat ( scene_material sc ( material_new `skin` ( v3_all 0.5 ) 0.0 0.5 ) )
    // two bones, each 1 long, along +Y; the child first in the list
    : ~ SceneNode lower ( scene_node_new `lower` 1 ( nothing ) )
    = . lower t ( v3 0.0 1.0 0.0 )
    : i nl ( scene_node sc lower )
    : i nu ( scene_node sc ( scene_node_new `upper` -1 ( nothing ) ) )
    : ~ Part p ( part_new mat )
    : ~ i k 0
    ~ < k 3 {
        : i _v ( part_vertex p ( v3 0.0 * 1.0 # f k 0.0 ) ( v3 1.0 0.0 0.0 ) 0.0 0.0 )
        ( vec_push [i32] . p joints # i32 0 ) ( vec_push [i32] . p joints # i32 1 ) ( vec_push [i32] . p joints # i32 0 ) ( vec_push [i32] . p joints # i32 0 )
        ( vec_push [f32] . p weights # f32 ? == k 2 0.0 1.0 ) ( vec_push [f32] . p weights # f32 ? == k 2 1.0 0.0 ) ( vec_push [f32] . p weights # f32 0.0 ) ( vec_push [f32] . p weights # f32 0.0 )
        = k + k 1
    }
    ( part_tri p 0 1 2 )
    : ~ Morph mo @ Morph { ( string_from `fat` ) ( vec_zeroed [f32] 9 ) ( vec_new [f32] ) }
    ( vec_put [f32] . mo pos 0 # f32 1.0 )
    ( vec_push [Morph] . p morphs mo )
    : i mesh ( scene_mesh sc ( mesh_of_part `arm` p mat ) )
    : ~ Skin sk @ Skin { ( string_from `bones` ) ( vec_new [i] ) ( vec_new [f32] ) nu }
    ( vec_push [i] . sk joints nu ) ( vec_push [i] . sk joints nl )
    : ~ Scatter b2 ( scatter_new `bind` 0 )
    ( scatter_push b2 ( aff_one ) )
    ( scatter_push b2 ( aff_move ( v3 0.0 -1.0 0.0 ) ) )
    ( vec_extend [f32] . sk bind . b2 at )
    : i skin ( scene_skin sc sk )
    : ~ What w ( mesh_at mesh )
    = . w skin skin
    : i arm ( scene_put sc `arm` w ( v3 5.0 5.0 5.0 ) )
    : ~ Anim a @ Anim { ( string_from `bend` ) ( vec_new [Motion] ) F }
    : ~ Motion turn @ Motion { nl @ Moves { Turn } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . turn times 0.0 ) ( vec_push [f] . turn times 2.0 )
    : Quat q ( quat_axis ( v3 0.0 0.0 1.0 ) PI )
    ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values 1.0 )
    ( vec_push [f] . turn values . q x ) ( vec_push [f] . turn values . q y ) ( vec_push [f] . turn values . q z ) ( vec_push [f] . turn values . q w )
    ( vec_push [Motion] . a motions turn )
    : ~ Motion shape @ Motion { arm @ Moves { Shape } @ Between { Step } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . shape times 0.0 ) ( vec_push [f] . shape times 1.0 )
    ( vec_push [f] . shape values 0.0 ) ( vec_push [f] . shape values 0.5 )
    ( vec_push [Motion] . a motions shape )
    : i an ( scene_anim sc a )
    ( ok `the scene holds together` == 0 ( string_len ( scene_problem sc ) ) )
    ( ok `its length` ( near ( scene_length sc an ) 2.0 1.0e-12 ) )
    : Pose p1 ( pose_at sc an 1.0 )
    // the tip, one along the lower bone, a quarter turn about (0, 1, 0)
    ( ok `a child before its parent` ( near3 ( aff_point ( vec_at [Aff] . p1 world nl ) ( v3 0.0 1.0 0.0 ) ) ( v3 -1.0 1.0 0.0 ) 1.0e-9 ) )
    ( ok `all animations: past the end the last key holds` ( near3 ( aff_point ( vec_at [Aff] . ( pose_all sc 9.0 ) world nl ) ( v3 0.0 1.0 0.0 ) ) ( aff_point ( vec_at [Aff] . ( pose_at sc an 2.0 ) world nl ) ( v3 0.0 1.0 0.0 ) ) 1.0e-9 ) )
    : Part bent ( pose_part sc p1 arm 0 )
    ( ok `a skin follows its bones, not its node` & ( near3 ( at3 . bent pos 2 ) ( v3 -1.0 1.0 0.0 ) 1.0e-6 ) ( near3 ( at3 . bent nrm 2 ) ( v3 0.0 1.0 0.0 ) 1.0e-6 ) )
    ( ok `a morph target half way` ( near3 ( at3 . bent pos 0 ) ( v3 0.5 0.0 0.0 ) 1.0e-6 ) )
    ( ok `the scene is as it was` ( near3 ( at3 . ( vec_at [Part] . ( vec_at [Mesh] . sc meshes mesh ) parts 0 ) pos 0 ) ( v3_zero ) 1.0e-9 ) )
    // the arm once more, under a node that moves
    : ~ Scene two ( scene_new `two` )
    : i _w ( scene_material two ( material_new `other` ( v3_all 0.1 ) 0.0 0.5 ) )
    : i base ( scene_put two `base` ( nothing ) ( v3 0.0 10.0 0.0 ) )
    ( scene_merge two sc base )
    : Pose p2 ( pose_all two 1.0 )
    : i arm2 ( scene_find two `arm` )
    ( ok `a scene in a scene` & & == 0 ( string_len ( scene_problem two ) ) == 1 . ( vec_at [Part] . ( vec_at [Mesh] . two meshes 0 ) parts 0 ) material ( near3 ( at3 . ( pose_part two p2 arm2 0 ) pos 2 ) ( v3 -1.0 11.0 0.0 ) 1.0e-6 ) )
    // two nodes that are each other's parent
    : ~ Scene loop ( scene_new `loop` )
    : i _a ( scene_node loop ( scene_node_new `a` 1 ( nothing ) ) )
    : i _b ( scene_node loop ( scene_node_new `b` 0 ( nothing ) ) )
    ( ok `a ring of parents ends` == 2 ( vec_len [Aff] . ( pose_at loop -1 0.0 ) world ) )
    : ~ Scene bad ( scene_new `bad` )
    : i _m ( scene_mesh bad ( mesh_of_part `ball` ( shape_sphere 1.0 8 ) 3 ) )
    ( ok `a material that is not there is told` > ( string_len ( scene_problem bad ) ) 0 )
}

@ main → i {
    ( shapes )
    ( polygons )
    ( poses )
    ( nurl_println ? == g_fail 0 `scene3d: all passed` `scene3d: FAILURES` )
    ^ ? == g_fail 0 0 1
}
