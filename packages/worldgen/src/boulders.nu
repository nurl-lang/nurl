// worldgen/boulders.nu — the stones that the ice left and the frost broke off: single ones as high as a house, some
// together, and slopes full of them, mostly under cliffs.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/flora/src/sprig.nu`
$ `world.nu`
$ `places.nu`
$ `road.nu`

// `size`: how far it is across, m, more or less; `turn`: which way it lies; `sunk`: how much of its size is in the ground;
// `mossy`: whether it has lain where it is for so long that moss covers it.
: Boulder { f x f z f size f turn f sunk b mossy i seed }

// How many stones a world has at most.
: i BOULDERS_MOST 9000

// May a stone of some size lie there: on the land, off the edge, and not where people go?
@ __lies_free World w Places had ( Vec Road ) roads f x f z f size → b {
    : f half - * 0.5 . . w plan size 24.0
    ? | > ( float_abs x ) half > ( float_abs z ) half { ^ F } {}
    ? > ( world_depth w x z ) 0.3 { ^ F } {}
    // (on steeper ground than some thirty-five degrees none comes to rest)
    ? < . ( world_normal w x z ) y 0.82 { ^ F } {}
    : V3 at ( v3 x 0.0 z )
    ~ a . had at { ? < ( float_sqrt + * - . a x x - . a x x * - . a z z - . a z z ) + 9.0 size { ^ F } {} }
    ~ way . had paths { ~ q way { ? < ( float_sqrt + * - . q x x - . q x x * - . q z z - . q z z ) + 2.0 size { ^ F } {} } }
    ~ r roads {
        // (from all of it, not from its points alone)
        : ~ i k 1
        ~ < k ( vec_len [V3] . r line ) {
            : V3 a ( vec_at [V3] . r line - k 1 )
            : V3 b2 ( vec_at [V3] . r line k )
            : f dx - . b2 x . a x
            : f dz - . b2 z . a z
            : f t ( f_clamp / + * - x . a x dx * - z . a z dz ( f_max 1.0e-9 + * dx dx * dz dz ) 0.0 1.0 )
            : f ox - x + . a x * t dx
            : f oz - z + . a z * t dz
            ? < ( float_sqrt + * ox ox * oz oz ) + + . r wide 1.0 * 0.6 size { ^ F } {}
            = k + k 1
        }
        ? & > . r round 0.0 < ( v3_dist @ V3 { . . r end x 0.0 . . r end z } at ) + + . r round 3.0 size { ^ F } {}
    }
    ^ T
}

// One that lies alone, as large as a room now and then, with what broke off it round its foot.
@ boulder_alone inout ( Vec Boulder ) out World w Places had ( Vec Road ) roads f x f z i seed → v {
    : ~ Luck l ( luck_new seed )
    : f t ( luck l 0.0 1.0 )
    : f size + 2.0 * 4.6 * t * t t
    ? ( __lies_free w had roads x z size ) {} { ^ }
    ( vec_push [Boulder] out @ Boulder { x z size ( luck l 0.0 6.2831853 ) ( luck l 0.10 0.24 ) F + seed 1 } )
    : i more ( luck_i l 6 )
    : ~ i k 0
    ~ < k more {
        : f a ( luck l 0.0 6.2831853 )
        : f far * size ( luck l 0.55 1.05 )
        ( __one out w had roads + x * far ( float_cos a ) + z * far ( float_sin a ) * size ( luck l 0.10 0.32 ) F l )
        = k + k 1
    }
}

@ __one inout ( Vec Boulder ) out World w Places had ( Vec Road ) roads f x f z f size b mossy inout Luck l → v {
    : f turn ( luck l 0.0 6.2831853 )
    // (a slope full of stones is stones all through, and the upper ones lie on those below)
    : f sunk ? mossy ( luck l -0.04 0.20 ) ( luck l 0.14 0.34 )
    : i seed + . l seed * 31 . l k
    ? ( __lies_free w had roads x z * 0.5 size ) { ( vec_push [Boulder] out @ Boulder { x z size turn sunk mossy seed } ) } {}
}

// Some that lie against each other, each as high as a person or more.
@ boulder_group inout ( Vec Boulder ) out World w Places had ( Vec Road ) roads f x f z i seed → v {
    : ~ Luck l ( luck_new seed )
    : i many + 3 ( luck_i l 4 )
    : f along ( luck l 0.0 6.2831853 )
    : ~ i k 0
    ~ < k many {
        : f s ( luck l 1.2 3.0 )
        : f d * 1.5 - # f k * 0.5 # f many
        : f aside ( luck l -1.3 1.3 )
        ( __one out w had roads + x - * d ( float_cos along ) * aside ( float_sin along ) + z + * d ( float_sin along ) * aside ( float_cos along ) s F l )
        = k + k 1
    }
}

// Ground full of them, `wide` m from its middle to its rim, the larger ones further down.
@ boulder_field inout ( Vec Boulder ) out World w Places had ( Vec Road ) roads f x f z f wide i seed → v {
    : ~ Luck l ( luck_new seed )
    : i many # i * 0.42 * wide wide
    : f here ( world_height w x z )
    : ~ i k 0
    ~ < k many {
        : f a ( luck l 0.0 6.2831853 )
        : f far * wide ( float_sqrt ( luck l 0.0 1.0 ) )
        // (longer across the slope's fall than wide: it is what slid)
        : f px + x * far ( float_cos a )
        : f pz + z * far ( float_sin a )
        : f t ( luck l 0.0 1.0 )
        : f low ( f_clamp / - here ( world_height w px pz ) ( f_max 2.0 * 0.6 wide ) 0.0 1.0 )
        ( __one out w had roads px pz + 0.5 * + 1.0 * 0.8 low * 1.3 * t * t t T l )
        = k + k 1
    }
}

// How high the land rises within some fifteen metres of a place, all in one go: what may have come down from there.
@ __hangs_over World w f x f z → f {
    : f here ( world_height w x z )
    : ~ f most 0.0
    : ~ i k 0
    ~ < k 8 {
        : f a * 0.7853981634 # f k
        = most ( f_max most - ( world_height w + x * 14.0 ( float_cos a ) + z * 14.0 ( float_sin a ) ) here )
        = k + k 1
    }
    ^ most
}

// What lies under the cliffs of a land: more the higher they are.
@ boulders_fallen inout ( Vec Boulder ) out World w Places had ( Vec Road ) roads i fields → v {
    : f half * 0.5 . . w plan size
    : i seed + . . w plan seed 9100
    : ~ i made 0
    : ~ i k 0
    ~ & & < k 40000 < made fields < ( vec_len [Boulder] out ) BOULDERS_MOST {
        : f x * half ( rand_between seed * 3 k -0.98 0.98 )
        : f z * half ( rand_between seed + * 3 k 1 -0.98 0.98 )
        ? & > . ( world_normal w x z ) y 0.82 < ( rand_between seed + * 3 k 2 0.0 1.0 ) ( f_smoothstep 6.5 12.0 ( __hangs_over w x z ) ) {
            ( boulder_field out w had roads x z ( rand_between + seed 1 k 4.5 11.0 ) + * seed 7 k )
            = made + made 1
        } {}
        = k + k 1
    }
}

// The stones of a land that nobody drew: what the ice left behind, here one and there some, and what fell.
@ boulders_strewn World w Places had ( Vec Road ) roads → ( Vec Boulder ) {
    : ~ ( Vec Boulder ) all ( vec_new [Boulder] )
    : f wide . . w plan size
    : f half * 0.5 wide
    : f km2 / * wide wide 1000000.0
    : i seed + . . w plan seed 9000
    : ~ i k 0
    ~ < k # i * 10.0 km2 { ( boulder_alone all w had roads * half ( rand_between seed * 2 k -0.98 0.98 ) * half ( rand_between seed + * 2 k 1 -0.98 0.98 ) + * seed 5 k ) = k + k 1 }
    = k 0
    ~ < k # i * 4.0 km2 { ( boulder_group all w had roads * half ( rand_between + seed 1 * 2 k -0.98 0.98 ) * half ( rand_between + seed 1 + * 2 k 1 -0.98 0.98 ) + * seed 3 k ) = k + k 1 }
    ( boulders_fallen all w had roads # i * 3.5 km2 )
    ^ all
}
