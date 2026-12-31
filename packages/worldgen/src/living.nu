// worldgen/living.nu — the forest and all that grows and lies in it, into a scene.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `world.nu`
$ `scatter.nu`
$ `deps/flora/src/tree.nu`
$ `grass.nu`
$ `plants.nu`
$ `rocks.nu`

// How much of the living things goes into the scene.
: Wild {
    f near  // trees are drawn needle by needle to this distance from the camera's way, m
    f middle  // and in the middle detail to this one
    f trees  // the furthest trees; 0: all
    f low  // the furthest low plants
    f full  // how far low plants stand in full number
    f clear  // no tree stands closer than this to the camera's way, m
    f gap  // squares of the low plants, m
}

@ wild_new → Wild { ^ @ Wild { 40.0 450.0 0.0 150.0 34.0 9.0 0.45 } }

// One form of a tree: its height, and its meshes.
: Form { Species species f height Growth growth i trunk i limbs i mid i far }

@ __forms inout Scene sc Plan p → ( Vec Form ) {
    : ( Vec Form ) out ( vec_new [Form] )
    : ~ i s 0
    ~ < s 3 {
        : Species sp ? == s 0 @ Species { Spruce } ? == s 1 @ Species { Pine } @ Species { Birch }
        : i first ( limb_meshes sc sp ( tree_materials sc sp . p autumn 1 ) + . p seed s )
        : ( Vec f ) hs ( vec_new [f] )
        ? == s 0 { ( vec_push [f] hs 5.0 ) ( vec_push [f] hs 10.0 ) ( vec_push [f] hs 16.0 ) ( vec_push [f] hs 23.0 ) } ? == s 1 { ( vec_push [f] hs 6.0 ) ( vec_push [f] hs 12.0 ) ( vec_push [f] hs 18.0 ) } { ( vec_push [f] hs 3.5 ) ( vec_push [f] hs 6.5 ) ( vec_push [f] hs 11.0 ) }
        : ~ i k 0
        ~ < k * 3 ( vec_len [f] hs ) {
            : i seed + + * . p seed 100 * s 40 k
            : Growth g ( growth_new sp ( vec_at [f] hs / k 3 ) seed )
            : TreeMats tm ( tree_materials sc sp . p autumn % k 3 )
            : i tr ( scene_mesh sc ( trunk_mesh g tm seed ) )
            : i mi ( scene_mesh sc ( tree_mesh g tm 1 seed ) )
            : i fa ( scene_mesh sc ( tree_mesh g tm 2 seed ) )
            ( vec_push [Form] out @ Form { sp ( vec_at [f] hs / k 3 ) g tr first mi fa } )
            = k + k 1
        }
        = s + s 1
    }
    // behind them the bent ones, one of each species
    = s 0
    ~ < s 3 {
        : Form like ( mem_dup ( vec_at [Form] out ? == s 0 6 ? == s 1 15 24 ) )
        : i seed + + * . p seed 100 * s 40 39
        : Growth g ( growth_bent . like species . like height seed BENT_CROOK )
        : TreeMats tm ( tree_materials sc . like species . p autumn 1 )
        : i tr ( scene_mesh sc ( trunk_mesh g tm seed ) )
        : i mi ( scene_mesh sc ( tree_mesh g tm 1 seed ) )
        : i fa ( scene_mesh sc ( tree_mesh g tm 2 seed ) )
        ( vec_push [Form] out @ Form { . like species . like height g tr . like limbs mi fa } )
        = s + s 1
    }
    ^ out
}

// The height a tree of that strength has.
@ tree_height i kind f v → f { ^ ? == kind 1 + 3.0 * 21.0 v ? == kind 3 + 1.8 * 11.0 v + 3.0 * 16.0 v }

// A place on the ground: turned by `turn`, leaning a little, along the slope by `along`
// (0: upright, 1: as the ground lies).
@ __placed World w f x f z f sink_ f turn f lean f leanto f along f k → Aff {
    : V3 g ( v3_lerp ( v3 0.0 1.0 0.0 ) ( world_normal w x z ) along )
    : V3 up ( v3_unit ( v3_add g @ V3 { * lean ( float_cos leanto ) 0.0 * lean ( float_sin leanto ) } ) )
    : V3 a @ V3 { ( float_cos turn ) 0.0 ( float_sin turn ) }
    : V3 zz ( v3_unit ( v3_cross a up ) )
    : V3 xx ( v3_cross up zz )
    ^ @ Aff { ( v3_scale xx k ) ( v3_scale up k ) ( v3_scale zz k ) @ V3 { x - ( world_height w x z ) sink_ z } }
}

@ __way_distance ( Vec V3 ) way f x f z → f {
    : ~ f m 1.0e18
    : ( Slice V3 ) s ( slice_from_vec [V3] way )
    : ~ i k 0
    ~ < k ( slice_len [V3] s ) {
        : V3 q ( slice_at [V3] s k )
        : f dx - . q x x
        : f dz - . q z z
        : f d + * dx dx * dz dz
        ? < d m { = m d } {}
        = k + k 1
    }
    ^ ( float_sqrt m )
}

// What was put into the scene, to say and to test.
: Census { i trees i near_trees i low i large }

// Where each mesh of the scene stands, until all is known.
: _Piles { ( Vec Scatter ) of ( Vec f ) give }

@ __piles Scene sc → _Piles {
    : ( Vec Scatter ) v ( vec_new [Scatter] )
    : ~ i k 0
    ~ < k ( vec_len [Mesh] . sc meshes ) { ( vec_push [Scatter] v ( scatter_new `wild` k ) ) = k + k 1 }
    ^ @ _Piles { v ( vec_zeroed [f] ( vec_len [Mesh] . sc meshes ) ) }
}

// (`root`: where the whole plant stands, which its parts lean about; `give`: how far)
@ __pile _Piles p i mesh Aff m f root f give → v {
    : ( Vec f32 ) at . ( vec_at [Scatter] . p of mesh ) at
    ( vec_push [f32] . ( vec_at [Scatter] . p of mesh ) root # f32 root )
    ( vec_put [f] . p give mesh give )
    ( push3 at . m x ) ( push3 at . m y ) ( push3 at . m z ) ( push3 at . m t )
}

@ __patch3 inout Scene sc i mat Part a i mat2 Part b → i {
    : ~ Mesh m ( mesh_new `patch` )
    : ~ Part x a
    : ~ Part y b
    = . x material mat
    = . y material mat2
    ? > ( part_triangles x ) 0 { ( vec_push [Part] . m parts x ) } {}
    ? > ( part_triangles y ) 0 { ( vec_push [Part] . m parts y ) } {}
    ^ ( scene_mesh sc m )
}

// The low plants' and stones' meshes: `variants` of each kind, kind k from (k - 1) · 3 on.
: i LOW_VARIANTS 3

@ __low_meshes inout Scene sc Plan p → ( Vec i ) {
    : f a . p autumn
    : i twig ( scene_material sc ( material_new `stem` ( v3 0.09 0.06 0.035 ) 0.0 0.8 ) )
    // (of the three patches one is red in autumn, one rust, one still green)
    : i berry ( scene_material sc ( leaf_material `blueberry` ( v3_lerp ( v3 0.060 0.105 0.022 ) ( v3 0.27 0.030 0.014 ) a ) 0.32 ( v3 1.2 1.3 0.6 ) 0.65 ) )
    : i berry1 ( scene_material sc ( leaf_material `blueberry` ( v3_lerp ( v3 0.068 0.112 0.026 ) ( v3 0.22 0.075 0.020 ) a ) 0.32 ( v3 1.2 1.3 0.6 ) 0.65 ) )
    : i berry2 ( scene_material sc ( leaf_material `lingonberry` ( v3_lerp ( v3 0.048 0.088 0.020 ) ( v3 0.075 0.085 0.022 ) a ) 0.25 ( v3 1.2 1.3 0.6 ) 0.65 ) )
    : i heather ( scene_material sc ( leaf_material `heather` ( v3_lerp ( v3 0.055 0.070 0.022 ) ( v3 0.10 0.06 0.022 ) a ) 0.15 ( v3_all 1.0 ) 0.7 ) )
    : i bells ( scene_material sc ( leaf_material `bells` ( v3_lerp ( v3 0.25 0.095 0.17 ) ( v3 0.20 0.09 0.07 ) a ) 0.35 ( v3_all 1.0 ) 0.6 ) )
    : i grass ( scene_material sc ( leaf_material `grass` ( v3_lerp ( v3 0.105 0.145 0.034 ) ( v3 0.30 0.21 0.07 ) a ) 0.40 ( v3 1.2 1.25 0.6 ) 0.5 ) )
    : i sedge ( scene_material sc ( leaf_material `sedge` ( v3_lerp ( v3 0.135 0.150 0.042 ) ( v3 0.34 0.17 0.05 ) a ) 0.38 ( v3 1.2 1.2 0.6 ) 0.5 ) )
    : i fern ( scene_material sc ( leaf_material `fern` ( v3_lerp ( v3 0.070 0.135 0.026 ) ( v3 0.31 0.19 0.045 ) a ) 0.42 ( v3 1.2 1.3 0.5 ) 0.5 ) )
    : i reed ( scene_material sc ( leaf_material `reed` ( v3_lerp ( v3 0.110 0.150 0.045 ) ( v3 0.36 0.27 0.12 ) a ) 0.35 ( v3 1.1 1.2 0.6 ) 0.45 ) )
    : i cotton ( scene_material sc ( leaf_material `cotton` ( v3 0.80 0.79 0.75 ) 0.45 ( v3_all 1.0 ) 0.8 ) )
    : i juniper ( scene_material sc ( leaf_material `juniper` ( v3 0.052 0.085 0.040 ) 0.15 ( v3_all 1.0 ) 0.6 ) )
    : i bush ( scene_material sc ( leaf_material `bush` ( v3_lerp ( v3 0.085 0.125 0.040 ) ( v3 0.45 0.15 0.025 ) a ) 0.38 ( v3 1.2 1.25 0.6 ) 0.65 ) )
    : i weed ( scene_material sc ( leaf_material `fireweed` ( v3_lerp ( v3 0.075 0.125 0.030 ) ( v3 0.34 0.07 0.03 ) a ) 0.35 ( v3 1.2 1.3 0.6 ) 0.5 ) )
    : i bloom ( scene_material sc ( leaf_material `bloom` ( v3_lerp ( v3 0.55 0.10 0.36 ) ( v3 0.60 0.52 0.48 ) a ) 0.45 ( v3_all 1.0 ) 0.5 ) )
    : i stone ( rock_material sc )
    : i wood ( scene_material sc ( material_new `dead wood` ( v3_all 1.0 ) 0.0 0.9 ) )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i kind 1
    ~ <= kind 14 {
        : ~ i v 0
        ~ < v LOW_VARIANTS {
            : i seed + * . p seed 1000 + * 10 kind v
            : f fv # f v
            : ~ Part x ( part_new 0 )
            : ~ Part y ( part_new 0 )
            : ~ i mx twig
            : ~ i my ? == v 0 berry ? == v 1 berry1 berry2
            ? == kind BERRY { ( shrub_patch x y seed 0.95 0.24 170 0.019 ) } {}
            ? == kind HEATHER { ( heather_patch x y seed 0.75 0.27 230 ) = mx heather = my bells } {}
            ? == kind GRASS { = x ( grass_patch seed 0.8 420 16 + 0.30 * 0.06 fv 0.0042 0.45 ) = mx grass } {}
            ? == kind SEDGE { = x ( grass_patch seed 0.8 520 9 0.62 0.0042 0.42 ) = mx sedge } {}
            ? == kind FERN { = x ( fern_part seed 0.62 ) = mx fern } {}
            ? == kind STONE { = x ( rock_part seed 3 ? == v 0 0.35 0.8 0.35 ) = mx stone } {}
            ? == kind BOULDER { = x ( rock_part seed 6 0.25 + 0.25 * 0.35 fv ) = mx stone } {}
            ? == kind REED { = x ( grass_patch seed 0.9 70 22 1.55 0.013 0.10 ) = mx reed } {}
            ? == kind COTTON { = x ( cotton_heads seed 0.8 16 0.42 ) = y ( grass_patch + seed 1 0.8 200 6 0.40 0.003 0.4 ) = mx cotton = my sedge } {}
            ? == kind JUNIPER { ( juniper_part x y seed + 1.0 * 0.5 fv ) = my juniper } {}
            ? == kind BUSH { ( bush_part x y seed + 0.75 * 0.3 fv 0.030 ) = my bush } {}
            ? == kind FIREWEED { ( fireweed_part x y seed 1.15 9 ) = mx weed = my bloom } {}
            ? == kind LOG { = x ( log_part seed + 6.0 * 2.5 fv 0.16 ) = mx wood } {}
            ? == kind STUMP { = x ( stump_part seed 0.17 ) = mx wood } {}
            ( vec_push [i] out ( __patch3 sc mx x my y ) )
            = v + v 1
        }
        = kind + kind 1
    }
    ^ out
}

// Forest, undergrowth, stones and fallen wood for a camera that goes along `way`: the
// detail of each thing and the number of the small ones follow from how near it comes.
@ world_life_into inout Scene sc GpuKit kit World w ( Vec V3 ) way Wild wild → Census {
    : Plan p . w plan
    : ( Vec Form ) forms ( __forms sc p )
    : ( Vec i ) low ( __low_meshes sc p )
    : _Piles piles ( __piles sc )
    : Soil so ( soil_new kit w way )
    : ~ Census c @ Census { 0 0 0 0 }
    : Stands t ( stand_trees kit w so )
    : i nt ( stands_len t )
    : ~ i k 0
    ~ < k nt {
        : f x ( stand_num t k 0 )
        : f z ( stand_num t k 1 )
        : i kind # i ( stand_num t k 2 )
        : i h0 ( hash3 . p seed k 5 0 )
        : f u1 ( hash_u01 h0 )
        : f u2 ( hash_u01 ( hash_mix h0 ) )
        : f u3 ( hash_u01 ( hash_mix + h0 1 ) )
        : f high * ( tree_height kind ( stand_num t k 3 ) ) + 0.9 * 0.2 u1
        // the form next in height, one of its three
        : i lo ? == kind 1 0 ? == kind 3 21 12
        : i many ? == kind 1 4 3
        : ~ i best 0
        : ~ i j 1
        ~ < j many {
            ? < ( float_abs ( float_log / high . ( vec_at [Form] forms + lo * 3 j ) height ) ) ( float_abs ( float_log / high . ( vec_at [Form] forms + lo * 3 best ) height ) ) { = best j } {}
            = j + j 1
        }
        : b bent & != kind 4 < ( hash_u01 ( hash_mix + h0 2 ) ) BENT_SHARE
        : Form fo ( vec_at [Form] forms ? bent + 30 ? == kind 1 0 ? == kind 3 2 1 + lo + * 3 best # i * 2.9999 u2 )
        : f d ( __way_distance way x z )
        // (nothing grows into the camera)
        ? | < d . wild clear & > . wild trees 0.0 > d . wild trees { = k + k 1 continue } {}
        : Aff at ( __placed w x z 0.06 * 6.283185 u3 * 0.035 u1 * 6.283185 u2 0.0 / high . fo height )
        = . c trees + . c trees 1
        // a birch gives way more than a pine, a dead tree hardly
        : f give ? == kind 4 0.004 ? == kind 3 0.022 0.012
        ? | < d . wild near & == kind 4 < d . wild middle {
            = . c near_trees + . c near_trees 1
            ( __pile piles . fo trunk at . . at t y give )
            ? != kind 4 { ~ b . . fo growth limbs { ( __pile piles + . fo limbs . b kind ( aff_mul at . b at ) . . at t y give ) } } {}
        } { ? != kind 4 { ( __pile piles ? < d . wild middle . fo mid . fo far at . . at t y give ) } {} }
        = k + k 1
    }
    : ~ i round 0
    ~ < round 2 {
        : Stands s ? == round 0 ( stand_undergrowth kit w so way . wild gap . wild low . wild full ) ( stand_large kit w so way * 4.0 . wild low * 5.0 . wild full )
        : i n ( stands_len s )
        ? == round 0 { = . c low n } { = . c large n }
        = k 0
        ~ < k n {
            : f x ( stand_num s k 0 )
            : f z ( stand_num s k 1 )
            : i kind # i ( stand_num s k 2 )
            : f g ( stand_num s k 3 )
            // (nor do reeds)
            ? & == kind REED < ( __way_distance way x z ) . wild clear { = k + k 1 continue } {}
            : i h0 ( hash3 . p seed k 6 round )
            : f u1 ( hash_u01 h0 )
            : f u2 ( hash_u01 ( hash_mix h0 ) )
            : f u3 ( hash_u01 ( hash_mix + h0 1 ) )
            // many small stones, few large ones
            : f size ? == kind STONE + 0.07 * 0.55 ( float_pow g 5.0 ) ? == kind BOULDER + 0.5 * 4.2 ( float_pow g 4.0 ) + 0.75 * 0.5 g
            : f into ? == kind STONE * 0.13 size ? == kind BOULDER * 0.16 size ? == kind LOG -0.10 0.0
            : b lying | | == kind STONE == kind BOULDER == kind LOG
            : Aff at ( __placed w x z into * 6.283185 u3 ? lying * 0.35 u1 * 0.10 u1 * 6.283185 u2 ? lying 0.9 ? <= kind 5 0.8 0.15 ? == kind LOG 1.0 size )
            // a colour of berry leaves goes on for some metres
            : f which ? == kind BERRY ( f_clamp + 0.5 + * 1.1 ( noise2 . p seed * 0.11 x * 0.11 z ) * 0.7 - u2 0.5 0.0 1.0 ) u2
            ( __pile piles ( vec_at [i] low + * - kind 1 LOW_VARIANTS # i * 2.9999 which ) at . . at t y ? | lying == kind STUMP 0.0 ? | == kind JUNIPER == kind BUSH 0.05 0.14 )
            = k + k 1
        }
        = round + round 1
    }
    = k 0
    ~ < k ( vec_len [Scatter] . piles of ) {
        : ~ Scatter s ( mem_dup ( vec_at [Scatter] . piles of k ) )
        = . s give ( vec_at [f] . piles give k )
        ? > ( scatter_len s ) 0 { : i _s ( scene_scatter sc s ) } {}
        = k + k 1
    }
    ^ c
}
