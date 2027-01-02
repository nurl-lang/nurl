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
    // what a function says is inside: a ball, a ring, and two balls that have grown together
    ( solid `field: ball` ( shape_field ( v3_all -1.2 ) ( v3_all 1.2 ) 0.05 \ V3 p → f { ^ - ( v3_len p ) 1.0 } ) 4.18879 0.02 )
    ( solid `field: ring` ( shape_field ( v3 -2.7 -0.7 -2.7 ) ( v3 2.7 0.7 2.7 ) 0.06 \ V3 p → f { : f r - ( float_sqrt + * . p x . p x * . p z . p z ) 2.0 ^ - ( float_sqrt + * r r * . p y . p y ) 0.5 } ) 9.8696 0.08 )
    ( solid `field: two balls` ( shape_field ( v3 -2.2 -1.3 -1.3 ) ( v3 2.2 1.3 1.3 ) 0.05 \ V3 p → f { : f a ( v3_len ( v3_sub p ( v3 0.6 0.0 0.0 ) ) ) : f b ( v3_len ( v3_add p ( v3 0.6 0.0 0.0 ) ) ) ^ - ? < a b a b 1.0 } ) 7.5063 0.03 )
    : Part cut ( shape_field ( v3_all 0.0 ) ( v3_all 1.2 ) 0.1 \ V3 p → f { ^ - ( v3_len p ) 1.0 } )
    ( ok `a field is left open where it reaches the box` & > ( part_triangles cut ) 100 ! ( closed cut ) )
    ( ok `a field with nothing inside makes nothing` == 0 ( part_vertices ( shape_field ( v3_all 0.0 ) ( v3_all 1.0 ) 0.1 \ V3 p → f { ^ 1.0 } ) ) )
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

// ── what is wrong with a scene is told ──

@ told s what Scene sc s part → v {
    : String w ( scene_problem sc )
    ( ok what >= ( slice_find_bytes ( string_bytes w ) 0 ( slice_of_str part ) ) 0 )
}

@ one_ball → Scene {
    : ~ Scene sc ( scene_new `ball` )
    : i mat ( scene_material sc ( material_new `m` ( v3_all 0.5 ) 0.0 0.5 ) )
    : i mesh ( scene_mesh sc ( mesh_of_part `ball` ( shape_sphere 1.0 8 ) mat ) )
    : i _n ( scene_put sc `ball` ( mesh_at mesh ) ( v3 1.0 2.0 3.0 ) )
    ^ sc
}

@ problems → v {
    ( ok `a ball alone is right` == 0 ( string_len ( scene_problem ( one_ball ) ) ) )
    : ~ Scene a ( one_ball )
    : ~ Material m ( material_new `x` ( v3_all 0.5 ) 0.0 0.5 )
    = . m nrm_tex ( tex_ref 7 )
    : i _m ( scene_material a m )
    ( told `a texture that is not there` a `a texture that is not there` )
    : ~ Scene b ( one_ball )
    : i _s ( scene_scatter b ( scatter_new `trees` 9 ) )
    ( told `a scatter of no mesh` b `a mesh that is not there` )
    : ~ Scene c ( one_ball )
    : ~ Skin sk @ Skin { ( string_from `bones` ) ( vec_new [i] ) ( vec_new [f32] ) -1 }
    ( vec_push [i] . sk joints 40 )
    : i _k ( scene_skin c sk )
    ( told `a joint that is no node` c `a joint that is no node` )
    : ~ Scene d ( one_ball )
    : ~ Anim an @ Anim { ( string_from `go` ) ( vec_new [Motion] ) F }
    ( vec_push [Motion] . an motions @ Motion { 33 @ Moves { Turn } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) } )
    : i _a ( scene_anim d an )
    ( told `an animation of no node` d `it moves a node that is not there` )
    : ~ Scene e ( one_ball )
    : i _r ( scene_node e ( scene_node_new `ring` 1 ( nothing ) ) )
    ( told `a node that is its own parent` e `its parents lead back to it` )
    : ~ Scene g ( one_ball )
    : ~ Part p ( shape_sphere 1.0 8 )
    ( vec_push [i32] . p joints # i32 0 )
    : i _p ( scene_mesh g ( mesh_of_part `half` p 0 ) )
    ( told `joints for one vertex only` g `not four joints and weights` )
}

// ── parts put together and cut, nodes placed by a matrix ──

@ parts_and_places → v {
    // a part with everything, joined to one with nothing but places
    : ~ Part rich ( shape_box ( v3_all 1.0 ) )
    : i n ( part_vertices rich )
    ( part_make_tangents rich )
    : ~ i k 0
    ~ < k * 4 n { ( vec_push [f32] . rich col # f32 0.5 ) ( vec_push [i32] . rich joints # i32 % k 4 ) ( vec_push [f32] . rich weights # f32 0.25 ) = k + k 1 }
    : ~ Morph mo @ Morph { ( string_from `up` ) ( vec_zeroed [f32] * 3 n ) ( vec_new [f32] ) }
    ( vec_put [f32] . mo pos 1 # f32 1.0 )
    ( vec_push [Morph] . rich morphs mo )
    : ~ Part bare ( part_new -1 )
    ( push3 . bare pos ( v3 0.0 0.0 0.0 ) ) ( push3 . bare pos ( v3 1.0 0.0 0.0 ) ) ( push3 . bare pos ( v3 0.0 1.0 0.0 ) )
    ( part_tri bare 0 1 2 )
    : ~ Part both ( mem_dup rich )
    ( part_join both bare ( aff_move ( v3 5.0 0.0 0.0 ) ) )
    : ~ Scene sc ( scene_new `j` )
    : i _a ( scene_mesh sc ( mesh_of_part `rich and bare` both -1 ) )
    : ~ Part other ( mem_dup bare )
    ( part_join other rich ( aff_one ) )
    : i _b ( scene_mesh sc ( mesh_of_part `bare and rich` other -1 ) )
    : Part cut ( part_split4 rich )
    : i _c ( scene_mesh sc ( mesh_of_part `cut` ( mem_dup cut ) -1 ) )
    ( ok `parts that have different lists join, and are whole` == 0 ( string_len ( scene_problem sc ) ) )
    : i m ( part_vertices cut )
    ( ok `a part cut in four keeps joints, tangents and morph targets` & & == ( vec_len [i32] . cut joints ) * 4 m == ( vec_len [f32] . cut tan ) * 4 m == ( vec_len [f32] . ( vec_at [Morph] . cut morphs 0 ) pos ) * 3 m )
    : ~ f worst 0.0
    = k 0
    ~ < k m {
        : ~ f sum 0.0
        : ~ i j 0
        ~ < j 4 { = sum + sum # f ( vec_at [f32] . cut weights + * 4 k j ) = j + j 1 }
        = worst ( f_max worst ( float_abs - sum 1.0 ) )
        = k + k 1
    }
    ( ok `  whose weights are still one together` < worst 1.0e-6 )
    // a node placed by a matrix, then turned by an animation
    : ~ Scene w ( one_ball )
    ( scene_place w 0 ( aff_move ( v3 5.0 6.0 7.0 ) ) )
    : ~ Anim an @ Anim { ( string_from `turn` ) ( vec_new [Motion] ) F }
    : ~ Motion turn @ Motion { 0 @ Moves { Turn } @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
    ( vec_push [f] . turn times 0.0 )
    ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values 1.0 ) ( vec_push [f] . turn values 0.0 ) ( vec_push [f] . turn values 0.0 )
    ( vec_push [Motion] . an motions turn )
    : i _n ( scene_anim w an )
    : Aff at ( vec_at [Aff] . ( pose_all w 0.0 ) world 0 )
    ( ok `a node placed by a matrix turns where it is` & ( near3 . at t ( v3 5.0 6.0 7.0 ) 1.0e-9 ) ( near3 . at x ( v3 -1.0 0.0 0.0 ) 1.0e-9 ) )
    // a ring of two, and one that hangs on it
    : ~ Scene ring ( scene_new `ring` )
    : ~ i q 0
    ~ < q 3 {
        : ~ SceneNode nd ( scene_node_new `n` ? == q 0 1 0 ( nothing ) )
        = . nd t ( v3 1.0 0.0 0.0 )
        : i _q ( scene_node ring nd )
        = q + q 1
    }
    : Pose rp ( pose_at ring -1 0.0 )
    ( ok `nodes of a ring stand on their own, what hangs on one goes with it` & & ( near . . ( vec_at [Aff] . rp world 0 ) t x 1.0 1.0e-12 ) ( near . . ( vec_at [Aff] . rp world 1 ) t x 1.0 1.0e-12 ) ( near . . ( vec_at [Aff] . rp world 2 ) t x 2.0 1.0e-12 ) )
    // a child before its hidden parent, and one below it; a long chain
    : ~ Scene hs ( scene_new `hidden` )
    : [i ups [i | 2 0 -1 -1]
    ~ u ups { : i _h ( scene_node hs ( scene_node_new `h` u ( nothing ) ) ) }
    : ~ SceneNode top ( mem_dup ( vec_at [SceneNode] . hs nodes 2 ) )
    = . top hidden T
    ( vec_put [SceneNode] . hs nodes 2 top )
    : Pose hp ( pose_at hs -1 0.0 )
    ( ok `what hangs on a hidden node is hidden` & & & ( vec_at [b] . hp hidden 0 ) ( vec_at [b] . hp hidden 1 ) ( vec_at [b] . hp hidden 2 ) ! ( vec_at [b] . hp hidden 3 ) )
    : ~ Scene deep ( scene_new `deep` )
    = q 0
    ~ < q 100000 { : i _d ( scene_node deep ( scene_node_new `d` - q 1 ( nothing ) ) ) = q + q 1 }
    ( ok `a chain of a hundred thousand` & == 100000 ( vec_len [b] . ( pose_at deep -1 0.0 ) hidden ) == 0 ( string_len ( scene_problem deep ) ) )
    // one mesh of many points, worn by many nodes
    : ~ Scene crowd ( scene_new `crowd` )
    : ~ Part big ( part_new -1 )
    = q 0
    ~ < q 100000 {
        ( push3 . big pos ( v3_zero ) )
        : ~ i c 0
        ~ < c 4 { ( vec_push [i32] . big joints # i32 % q 3 ) ( vec_push [f32] . big weights # f32 0.25 ) = c + c 1 }
        = q + q 1
    }
    : i worn ( scene_mesh crowd ( mesh_of_part `big` big -1 ) )
    : ( Vec i ) three ( vec_new [i] )
    ( vec_push [i] three 0 ) ( vec_push [i] three 1 ) ( vec_push [i] three 2 )
    : ( Vec i ) two ( vec_new [i] )
    ( vec_push [i] two 0 ) ( vec_push [i] two 1 )
    : i sk3 ( scene_skin crowd @ Skin { ( string_from `three` ) three ( vec_new [f32] ) -1 } )
    : i sk2 ( scene_skin crowd @ Skin { ( string_from `two` ) two ( vec_new [f32] ) -1 } )
    = q 0
    ~ < q 20000 { : ~ SceneNode w ( scene_node_new `w` -1 ( mesh_at worn ) ) = . w skin sk3 : i _w ( scene_node crowd w ) = q + q 1 }
    ( ok `a mesh of 100,000 points worn 20,000 times` == 0 ( string_len ( scene_problem crowd ) ) )
    : ~ SceneNode less ( scene_node_new `less` -1 ( mesh_at worn ) )
    = . less skin sk2
    : i _l ( scene_node crowd less )
    ( ok `…and one of them by a skin that has too few joints` ( string_contains ( scene_problem crowd ) `less` ) )
    // normals stay as long as one
    : ~ Scene mm ( scene_new `morph` )
    : ~ Part f1 ( mem_dup bare )
    ( part_make_normals f1 )
    : ~ Morph lean @ Morph { ( string_from `lean` ) ( vec_zeroed [f32] 9 ) ( vec_zeroed [f32] 9 ) }
    ( vec_put [f32] . lean nrm 0 # f32 1.0 )
    ( vec_push [Morph] . f1 morphs lean )
    : ~ Mesh me ( mesh_of_part `m` f1 -1 )
    ( vec_push [f] . me weights 1.0 )
    : i mn ( scene_put mm `m` ( mesh_at ( scene_mesh mm me ) ) ( v3_zero ) )
    ( ok `a morphed normal is as long as one` ( near ( v3_len ( at3 . ( pose_part mm ( pose_at mm -1 0.0 ) mn 0 ) nrm 0 ) ) 1.0 1.0e-6 ) )
}

@ main → i {
    ( problems )
    ( parts_and_places )
    ( shapes )
    ( polygons )
    ( poses )
    ( nurl_println ? == g_fail 0 `scene3d: all passed` `scene3d: FAILURES` )
    ^ ? == g_fail 0 0 1
}
