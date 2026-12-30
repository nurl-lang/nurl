// world3d/land.nu — a place in a made world to film in.
//
//   : Site pl ( site_new kit sc ( site_wish 7 ) eyes )
//
// The scene gets the land, the water and everything that grows there. `. pl hub` is a
// node at the ground of the view that was found: what hangs on it is placed from there,
// +Y up and -Z the way the view looks.

$ `stdlib/core/vec.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/worldgen/src/worldgen.nu`

: | Sort { Lake Ridge River Clearing }

// `nth`: the best place of its sort is 0. `wild`: how much grows, and how near.
: SiteWish { Plan plan Sort sort i nth Wild wild }

@ site_wish i seed → SiteWish { ^ @ SiteWish { ( plan_new seed ) @ Sort { Lake } 0 ( wild_new ) } }

: Site { World world i hub Aff at f around V3 eye V3 to }

// `eyes`: where the camera will be, from the place; near them plants are drawn in full.
@ site_new GpuKit kit inout Scene sc SiteWish wish ( Vec V3 ) eyes → Site {
    : World w ( world_new kit . wish plan )
    : View v ?? . wish sort {
        Lake → ( world_find_lake w . wish nth )
        Ridge → ( world_find_ridge w . wish nth )
        River → ( world_find_river w . wish nth )
        Clearing → ( world_find_clearing w . wish nth )
    }
    : V3 d ( v3_sub . v at . v eye )
    : V3 ahead ( v3_unit ( v3 . d x 0.0 . d z ) )
    : V3 up ( v3 0.0 1.0 0.0 )
    : V3 from ( v3 . . v eye x ( world_surface w . . v eye x . . v eye z ) . . v eye z )
    : Aff m @ Aff { ( v3_unit ( v3_cross ahead up ) ) up ( v3_neg ahead ) from }
    ( world_ground_into sc kit w )
    : ( Vec V3 ) way ( vec_new [V3] )
    ~ e eyes { ( vec_push [V3] way ( aff_point m e ) ) }
    ? == ( vec_len [V3] way ) 0 { ( vec_push [V3] way . v eye ) } {}
    : Census _c ( world_life_into sc kit w way . wish wild )
    : i hub ( scene_put_as sc `place` ( nothing ) m )
    : V3 eye ( v3 0.0 - . . v eye y . from y 0.0 )
    : f rise / . d y ( f_max 0.001 ( float_sqrt + * . d x . d x * . d z . d z ) )
    ^ @ Site { w hub m ( float_atan2 . ahead x - 0.0 . ahead z ) eye ( v3_add eye ( v3 0.0 * 10.0 rise -10.0 ) ) }
}

// The land's (or the water's) height at x, z, all from the place.
@ site_height Site p f x f z → f {
    : V3 q ( aff_point . p at ( v3 x 0.0 z ) )
    ^ - ( world_surface . p world . q x . q z ) . . . p at t y
}

// The same without the small bumps: what somebody who walks there feels.
@ site_walk Site p f x f z → f {
    : ~ f sum 0.0
    : ~ i k 0
    ~ < k 9 { = sum + sum ( site_height p + x * 1.2 # f - % k 3 1 + z * 1.2 # f - / k 3 1 ) = k + k 1 }
    ^ / sum 9.0
}

// Heights round the place as `falls_land` takes them: n × n of them, `step` apart.
@ site_field Site p i n f step → ( Vec f ) {
    : ( Vec f ) o ( vec_with_cap [f] * n n )
    : f half * * 0.5 step # f - n 1
    : ~ i j 0
    ~ < j n {
        : ~ i k 0
        ~ < k n { ( vec_push [f] o ( site_height p - * step # f k half - * step # f j half ) ) = k + k 1 }
        = j + j 1
    }
    ^ o
}
