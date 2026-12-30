// worldgen/views.nu — places worth looking from, and the way of a camera through the
// land.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `world.nu`

: View { V3 eye V3 at }

// What a look from `eye` towards the angle `yaw` meets, out to `reach` m: the share of
// open water among what is seen near by (up to 500 m), the height of the skyline over the
// horizon and of the nearest obstacle (as rise over run), and how far the skyline is.
: Sight { f water f sky f near f far }

@ world_sight World w V3 eye f yaw f reach → Sight {
    : f dx ( float_sin yaw )
    : f dz - 0.0 ( float_cos yaw )
    : f half * 0.49 . . w plan size
    : ~ f d 6.0
    : ~ f top -10.0
    : ~ f near -10.0
    : ~ f far 0.0
    : ~ f wet 0.0
    : ~ f seen 0.0
    ~ < d reach {
        : f x + . eye x * d dx
        : f z + . eye z * d dz
        ? | > ( float_abs x ) half > ( float_abs z ) half { break } {}
        : f rise / - ( world_surface w x z ) . eye y d
        ? < d 500.0 {
            = seen + seen 1.0
            ? & > ( world_depth w x z ) 0.05 > rise - top 0.002 { = wet + wet 1.0 } {}
        } {}
        ? > rise top { = top rise = far d } {}
        ? < d 220.0 { = near top } {}
        = d * d 1.06
    }
    ^ @ Sight { / wet ( f_max 1.0 seen ) top near far }
}

: Lookout { f score V3 eye f yaw f rise }

// The best of many looks: eyes at up to `tries` places that `fits` gives a height over the
// surface for (below 0: not there), `score` for each look in 24 directions. Good places
// lie apart: `k` picks the k-th best that is at least 700 m from those before it.
@ __find World w i k i tries i salt ( @ f f f ) fits ( @ f Sight ) score → View {
    : ( Vec Lookout ) best ( vec_new [Lookout] )
    : f half * 0.38 . . w plan size
    : ~ i t 0
    ~ < t tries {
        : f x ( rand_between + salt . . w plan seed * 2 t - 0.0 half half )
        : f z ( rand_between + salt . . w plan seed + * 2 t 1 - 0.0 half half )
        : f up ( fits x z )
        ? > up 0.0 {
            : V3 eye @ V3 { x + up ( world_surface w x z ) z }
            : ~ Lookout b @ Lookout { -1.0e9 eye 0.0 0.0 }
            : ~ i j 0
            ~ < j 24 {
                : f yaw * 0.2617993878 # f j
                : Sight s ( world_sight w eye yaw 5200.0 )
                : Sight sl ( world_sight w eye - yaw 0.22 5200.0 )
                : Sight sr ( world_sight w eye + yaw 0.22 5200.0 )
                : f v + ( score s ) * 0.5 + ( score sl ) ( score sr )
                ? > v . b score { = b @ Lookout { v eye yaw . s sky } } {}
                = j + j 1
            }
            ( vec_push [Lookout] best b )
        } {}
        = t + t 1
    }
    ( sort_by [Lookout] best \ Lookout a Lookout b → i { ^ ? > . a score . b score -1 ? < . a score . b score 1 0 } )
    : ( Vec V3 ) had ( vec_new [V3] )
    ~ s best {
        : ~ b apart T
        ~ h had { ? < ( v3_dist h . s eye ) 700.0 { = apart F } {} }
        ? apart {
            ? == ( vec_len [V3] had ) k { ^ ( __view_of s ) } {}
            ( vec_push [V3] had . s eye )
        } {}
    }
    ? > ( vec_len [Lookout] best ) 0 { ^ ( __view_of ( vec_at [Lookout] best 0 ) ) } {}
    : f y + 30.0 ( world_surface w 0.0 0.0 )
    ^ @ View { ( v3 0.0 y 0.0 ) ( v3 0.0 y -100.0 ) }
}

@ __view_of Lookout s → View {
    : f up ( f_clamp * 0.4 . s rise -0.10 0.05 )
    ^ @ View { . s eye ( v3_add . s eye ( v3 * 100.0 ( float_sin . s yaw ) * 100.0 up - 0.0 * 100.0 ( float_cos . s yaw ) ) ) }
}

// A lake's shore with mountains behind the water; the k-th best.
@ world_find_lake World w i k → View {
    ^ ( __find w k 60000 11 \ f x f z → f {
        : f d ( world_to_water w x z )
        ? | < d 3.0 > d 9.0 { ^ -1.0 }
        ? > ( world_height w x z ) . . w plan trees { ^ -1.0 }
        ^ 1.6
    } \ Sight s → f { ^ - - + * 2.0 ( f_min . s water 0.75 ) * 5.0 ( f_min . s sky 0.24 ) * 8.0 ( f_max 0.0 - . s near 0.03 ) * 6.0 ( f_max 0.0 - . s sky 0.32 ) } )
}

// From a height with water in the valley below and mountains far away.
@ world_find_ridge World w i k → View {
    ^ ( __find w k 6000 12 \ f x f z → f {
        : f y ( world_height w x z )
        ? | < y * 0.45 . . w plan relief < . ( world_normal w x z ) y 0.8 { ^ -1.0 }
        ^ 2.2
    } \ Sight s → f { ^ - + * 0.00025 . s far * 3.0 ( f_min 0.12 . s sky ) * 6.0 ( f_max 0.0 + 0.10 . s near ) } )
}

// In a river, or on its bank, looking along it.
@ world_find_river World w i k → View {
    : f half * 0.5 . . w plan size
    : f cell ( plan_cell . w plan )
    : ( Vec Lookout ) best ( vec_new [Lookout] )
    : Lines l . w rivers
    : i np ( lines_len l )
    : ~ i q 40
    ~ < q - np 60 {
        : f x - * cell ( line_get l q 0 ) half
        : f z - * cell ( line_get l q 2 ) half
        : i id ( vec_at [i] . l line q )
        : f mid * 0.38 . . w plan size
        ? & & & == ( vec_at [i] . l line - q 40 ) id == ( vec_at [i] . l line + q 30 ) id & < ( float_abs x ) mid < ( float_abs z ) mid < ( world_height w x z ) . . w plan trees {
            // up the river: its rapids fall towards the eye
            : f ux - * cell ( line_get l - q 12 0 ) + half x
            : f uz - * cell ( line_get l - q 12 2 ) + half z
            : f yaw ( float_atan2 ux - 0.0 uz )
            : V3 eye @ V3 { x + 1.5 ( world_surface w x z ) z }
            : Sight s ( world_sight w eye yaw 5200.0 )
            : f fall ( line_get l - q 6 5 )
            : f v + + + * 1.3 . s water * 4.0 ( f_min 0.35 . s sky ) * 6.0 ( f_min 0.07 fall ) * 0.05 ( line_get l q 3 )
            ( vec_push [Lookout] best @ Lookout { v eye yaw . s sky } )
        } {}
        = q + q 7
    }
    ( sort_by [Lookout] best \ Lookout a Lookout b → i { ^ ? > . a score . b score -1 ? < . a score . b score 1 0 } )
    : ( Vec V3 ) had ( vec_new [V3] )
    ~ s best {
        : ~ b apart T
        ~ h had { ? < ( v3_dist h . s eye ) 500.0 { = apart F } {} }
        ? apart {
            ? == ( vec_len [V3] had ) k { ^ ( __view_of s ) } {}
            ( vec_push [V3] had . s eye )
        } {}
    }
    ^ ( world_find_lake w k )
}

// A clearing in the forest: open, level ground low enough for tall trees. `open` is asked
// from the shape of the land alone; `world_life_into` leaves the camera its room.
@ world_find_clearing World w i k → View {
    ^ ( __find w k 20000 13 \ f x f z → f {
        : f y ( world_height w x z )
        : f m ( world_wetness w x z )
        ? | | | > y - . . w plan trees 130.0 < . ( world_normal w x z ) y 0.985 > m 0.55 < ( world_to_water w x z ) 25.0 { ^ -1.0 } {}
        // level for some way round, no knoll
        : ~ i j 0
        ~ < j 12 {
            : f a * 0.5235987756 # f j
            : f r ? == & j 1 0 9.0 20.0
            ? > ( float_abs - ( world_height w + x * r ( float_cos a ) + z * r ( float_sin a ) ) y ) * 0.10 r { ^ -1.0 } {}
            = j + j 1
        }
        ^ 1.6
    } \ Sight s → f { ^ - * 4.0 ( f_min 0.35 . s sky ) * 6.0 ( f_max 0.0 - . s near 0.05 ) } )
}
