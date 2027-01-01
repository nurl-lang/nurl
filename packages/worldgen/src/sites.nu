// worldgen/sites.nu — what kind of ground each place is to a plant: forest types.
//
// How well the soil feeds follows from where water gathers and from the bedrock, which goes
// on for some hundred metres. The types come out in the shares they have in Finland's
// woods: lichen and heather heaths 5.5 %, lingonberry 34.9 %, bilberry 42.9 %, wood sorrel
// 14.2 % and herb-rich groves 0.9 %, those most often in valleys and by brooks.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/flora/src/species.nu`
$ `world.nu`

// `steps`: scores of the soil at places all over the land, from the poorest on.
: Sites { ( Vec f ) steps }

@ __soil World w f x f z → f {
    : i s + . . w plan seed 900
    : V3 at @ V3 { * 0.0011 x 0.0 * 0.0011 z }
    : f rock + ( fbm3 s at 3 2.0 0.5 ) * 0.35 ( fbm3 + s 7 ( v3_scale at 5.0 ) 2 2.0 0.5 )
    : f y ( world_height w x z )
    // a hollow gathers what a ridge loses
    : f r 45.0
    : f bow / - * 0.25 + + + ( world_height w + x r z ) ( world_height w - x r z ) ( world_height w x + z r ) ( world_height w x - z r ) y r
    ^ + + * 1.0 rock * 1.3 - ( world_wetness w x z ) 0.4 * 2.2 ( f_clamp bow -0.25 0.25 )
}

@ sites_new World w → Sites {
    : ( Vec f ) v ( vec_new [f] )
    : f half * 0.46 . . w plan size
    : ~ i k 0
    ~ < k 12000 {
        : f x ( rand_between + . . w plan seed 901 * 2 k - 0.0 half half )
        : f z ( rand_between + . . w plan seed 901 + * 2 k 1 - 0.0 half half )
        ? & < ( world_depth w x z ) 0.01 < ( world_height w x z ) + 40.0 . . w plan trees { ( vec_push [f] v ( __soil w x z ) ) } {}
        = k + k 1
    }
    ? == 0 ( vec_len [f] v ) { ( vec_push [f] v 0.0 ) } {}
    ( sort_by [f] v \ f a f b → i { ^ ? < a b -1 ? > a b 1 0 } )
    ^ @ Sites { v }
}

// The share of all places whose soil is poorer.
@ __rank Sites s f score → f {
    : ~ i lo 0
    : ~ i hi ( vec_len [f] . s steps )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < ( vec_at [f] . s steps mid ) score { = lo + mid 1 } { = hi mid }
    }
    ^ / # f lo # f ( vec_len [f] . s steps )
}

// From that share to the scale of `Habitat`: between two types it goes over smoothly.
@ __rich_of f rank → f {
    ? < rank 0.055 { ^ ( f_lerp 0.0 0.22 / rank 0.055 ) } {}
    ? < rank 0.404 { ^ ( f_lerp 0.26 0.44 / - rank 0.055 0.349 ) } {}
    ? < rank 0.833 { ^ ( f_lerp 0.46 0.64 / - rank 0.404 0.429 ) } {}
    ? < rank 0.988 { ^ ( f_lerp 0.66 0.86 / - rank 0.833 0.155 ) } {}
    ^ ( f_lerp 0.90 1.0 / - rank 0.988 0.012 )
}

// What a plant finds at (x, z).
@ habitat_at Sites s World w f x f z → Habitat {
    : V3 n ( world_normal w x z )
    : f slope / ( float_sqrt + * . n x . n x * . n z . n z ) ( f_max 0.05 . n y )
    : f moist ( world_wetness w x z )
    : f near ( world_to_water w x z )
    : f y ( world_height w x z )
    // flat and wet is a mire; a shore is wet, whatever the soil
    : f bog * ( f_smoothstep 0.56 0.72 moist ) - 1.0 ( f_smoothstep 0.06 0.16 slope )
    : f shore - 1.0 ( f_smoothstep 4.0 16.0 near )
    : f wet ( f_max ( f_max ( f_lerp 0.08 0.66 ( f_smoothstep 0.12 0.62 moist ) ) bog ) * 0.88 shore )
    : f soil ( f_max ( __rich_of ( __rank s ( __soil w x z ) ) ) * 0.78 * shore ( f_smoothstep 0.1 0.4 moist ) )
    // (peat feeds little, but where water comes through it from the ground some more)
    : f peat + 0.24 * 0.55 ( fbm3 + . . w plan seed 930 @ V3 { * 0.006 x 0.0 * 0.006 z } 3 2.0 0.5 )
    : f rich ( f_lerp soil ( f_clamp peat 0.04 0.60 ) * bog - 1.0 shore )
    : f up ( f_smoothstep - . . w plan trees 190.0 . . w plan trees y )
    ^ @ Habitat { rich wet ( f_max 0.22 * 0.6 ( f_max bog shore ) ) slope ? > slope 0.02 / . n z ( f_max 0.02 ( float_sqrt + * . n x . n x * . n z . n z ) ) 0.0 + 0.30 * 0.62 up . . w plan autumn }
}

// How likely each species is to stand there, added up: the last number is all of them.
// Trees of a kind keep together.
@ tree_odds World w ( Vec TreeKind ) all Habitat at f x f z → ( Vec f ) {
    : i seed + . . w plan seed 950
    : ( Vec f ) out ( vec_with_cap [f] ( vec_len [TreeKind] all ) )
    : ~ f sum 0.0
    ~ sp all {
        : f suits ( tree_suits sp at )
        ? < suits 0.01 {} { = sum + sum * * suits . sp often ( float_exp * 2.6 ( fbm3 + seed ( vec_len [f] out ) @ V3 { * 0.008 x 0.0 * 0.008 z } 2 2.0 0.5 ) ) }
        ( vec_push [f] out sum )
    }
    ^ out
}

// How old the wood is there, in years: it goes on for a while, then it is another's turn.
@ wood_years World w f x f z → f {
    ^ ( f_lerp 16.0 135.0 ( f_smoothstep -0.42 0.42 ( fbm3 + . . w plan seed 970 @ V3 { * 0.0042 x 0.0 * 0.0042 z } 2 2.0 0.5 ) ) )
}
