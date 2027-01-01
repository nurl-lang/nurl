// worldgen/places.nu — what people left in the land: a hut that is open to all, lean-tos by the
// water, a boat that nobody fetched, and the paths trodden between them. There is little of it.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/heap.nu`
$ `deps/vmath/src/vmath.nu`
$ `world.nu`

: | PlaceKind { Hut LeanTo OldBoat }

// `turn`: where its front looks, radians, 0 along +z and a quarter turn along +x.
: Homestead { PlaceKind kind f x f z f turn }

// Paths as points some four metres apart.
: Places { ( Vec Homestead ) at ( Vec ( Vec V3 ) ) paths }

// How uneven the ground is round a place, as the steepest way from its middle.
@ __uneven World w f x f z f r → f {
    : f y ( world_height w x z )
    : ~ f most 0.0
    : ~ i k 0
    ~ < k 8 {
        : f a * 0.7853981634 # f k
        = most ( f_max most / ( float_abs - ( world_height w + x * r ( float_cos a ) + z * r ( float_sin a ) ) y ) r )
        = k + k 1
    }
    ^ most
}

// Is there no water within r m?
@ __dry_round World w f x f z f r → b {
    : ~ i k 0
    ~ < k 25 {
        ? > ( world_depth w + x * r - * 0.5 # f % k 5 1.0 + z * r - * 0.5 # f / k 5 1.0 ) 0.0 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __far_from ( Vec Homestead ) had f x f z f room → b {
    ~ p had { ? < ( v3_len ( v3 - . p x x 0.0 - . p z z ) ) room { ^ F } {} }
    ^ T
}

// Which way the nearest water lies, looked for up to 130 m.
@ __to_water World w f x f z → f {
    : ~ f best 1.0e9
    : ~ f turn 0.0
    : ~ i k 0
    ~ < k 24 {
        : f a * 0.2617993878 # f k
        : ~ f d 4.0
        ~ < d ( f_min best 130.0 ) { ? > ( world_depth w + x * d ( float_sin a ) + z * d ( float_cos a ) ) 0.1 { = best d = turn a } {} = d + d 4.0 }
        = k + k 1
    }
    ^ turn
}

// The places of a world; `much`: 1 for a wild land of eight kilometres by eight.
@ places_of World w f much → Places {
    : Places o @ Places { ( vec_new [Homestead] ) ( vec_new [( Vec V3 )] ) }
    ? <= much 0.0 { ^ o } {}
    : f half - * 0.5 . . w plan size 260.0
    : i seed + . . w plan seed 7300
    : f share * much / * . . w plan size . . w plan size 6.7108864e7
    // dwellings stand dry and level, with a lake in sight and trees round them
    : i dwellings ( __some * 6.0 share )
    : ~ i k 0
    ~ & < k 160000 < ( vec_len [Homestead] . o at ) dwellings {
        : f x ( rand_between seed * 2 k - 0.0 half half )
        : f z ( rand_between seed + * 2 k 1 - 0.0 half half )
        : f near ( world_to_water w x z )
        : b hut < ( vec_len [Homestead] . o at ) ( _max_one / dwellings 3 )
        ? & & & & > near ? hut 24.0 12.0 < near ? hut 90.0 45.0 < ( world_wetness w x z ) 0.62 < ( world_height w x z ) - . . w plan trees 20.0 < ( __uneven w x z 7.0 ) 0.13 {
            ? & ( __far_from . o at x z 900.0 ) ( __dry_round w x z 8.0 ) { ( vec_push [Homestead] . o at @ Homestead { ? hut @ PlaceKind { Hut } @ PlaceKind { LeanTo } x z ( __to_water w x z ) } ) } {}
        } {}
        = k + k 1
    }
    // each has a path to the nearest that came before it
    = k 1
    ~ < k ( vec_len [Homestead] . o at ) {
        : Homestead a ( vec_at [Homestead] . o at k )
        : ~ f best 1.0e9
        : ~ i to -1
        : ~ i j 0
        ~ < j k {
            : Homestead b2 ( vec_at [Homestead] . o at j )
            : f d ( v3_len ( v3 - . a x . b2 x 0.0 - . a z . b2 z ) )
            ? < d best { = best d = to j } {}
            = j + j 1
        }
        ? & >= to 0 < best 4200.0 {
            : Homestead b2 ( vec_at [Homestead] . o at to )
            : ( Vec V3 ) way ( path_between w ( __door a ) ( __door b2 ) )
            ? > ( vec_len [V3] way ) 1 { ( vec_push [( Vec V3 )] . o paths way ) } {}
        } {}
        = k + k 1
    }
    // boats lie where a shore is flat, half in the water
    : i boats + ( vec_len [Homestead] . o at ) ( __some * 4.0 share )
    = k 0
    ~ & < k 90000 < ( vec_len [Homestead] . o at ) boats {
        : f x ( rand_between + seed 500000 * 2 k - 0.0 half half )
        : f z ( rand_between + seed 500000 + * 2 k 1 - 0.0 half half )
        : f near ( world_to_water w x z )
        ? & & > near 0.5 < near 4.0 < ( __uneven w x z 4.0 ) 0.30 {
            : f turn ( __to_water w x z )
            ? & & ( __far_from . o at x z 700.0 ) > ( world_depth w + x * 22.0 ( float_sin turn ) + z * 22.0 ( float_cos turn ) ) 0.5 < ( world_height w x z ) . . w plan trees { ( vec_push [Homestead] . o at @ Homestead { @ PlaceKind { OldBoat } x z + turn ( rand_between seed + 900000 k -0.5 0.5 ) } ) } {}
        } {}
        = k + k 1
    }
    ^ o
}

@ __some f x → i { ^ # i ( float_floor + 0.5 x ) }

@ _max_one i x → i { ^ ? > x 1 x 1 }

// A path begins in front of the door.
@ __door Homestead p → V3 { ^ @ V3 { + . p x * 4.5 ( float_sin . p turn ) 0.0 + . p z * 4.5 ( float_cos . p turn ) } }

// The deepest water one wades through on a path, m.
: f FORD 0.7

: _Reached { f guess i at }

// The way somebody would walk from a to b: round hills rather than over them, round water, and
// over mires only where it is much shorter. Empty where there is none.
@ path_between World w V3 a V3 b2 → ( Vec V3 ) {
    : f cell 16.0
    : f size . . w plan size
    : i n # i / size cell
    : f half * 0.5 size
    : ( Vec V3 ) out ( vec_new [V3] )
    // (further from the water than this there is none on the way to the next square: the distance is known at the
    // world's own places, and is between them as uneven as they are wide apart)
    : f inland + 30.0 * 3.0 ( plan_cell . w plan )
    : i from ( __cell_of a cell half n )
    : i goal ( __cell_of b2 cell half n )
    : ( Vec f ) cost ( vec_zeroed [f] * n n )
    : ( Vec i ) came ( vec_zeroed [i] * n n )
    : ( Heap _Reached ) open ( heap_new [_Reached] )
    : ( @ i _Reached _Reached ) less \ _Reached p _Reached q → i { ^ ? < . p guess . q guess -1 ? > . p guess . q guess 1 0 }
    // (`cost` is one more than it is, so that 0 says nobody has been there)
    ( vec_put [f] cost from 1.0 )
    ( vec_put [i] came from -1 )
    ( heap_push [_Reached] open @ _Reached { 0.0 from } less )
    : ~ b there F
    ~ ! there {
        ?? ( heap_pop [_Reached] open less ) {
            T r → {
                : i q . r at
                ? == q goal { = there T } {
                    : i cx % q n
                    : i cz / q n
                    : f here ( vec_at [f] cost q )
                    : f y ( __at_cell w q n cell half )
                    : ~ i k 0
                    ~ < k 8 {
                        : i dx ?? k { 0 → 1 1 → -1 2 → 0 3 → 0 4 → 1 5 → 1 6 → -1 _ → -1 }
                        : i dz ?? k { 0 → 0 1 → 0 2 → 1 3 → -1 4 → 1 5 → -1 6 → 1 _ → -1 }
                        : i x + cx dx
                        : i z + cz dz
                        ? & & & > x 1 > z 1 < x - n 2 < z - n 2 {
                            : i to + * z n x
                            : f px - * cell + 0.5 # f x half
                            : f pz - * cell + 0.5 # f z half
                            // (what lies between two squares counts, too)
                            : f deep ? > ( world_to_water w px pz ) inland 0.0 ( __deepest w - px * cell # f dx - pz * cell # f dz px pz )
                            : f far * cell ? < k 4 1.0 1.4142135624
                            : f steep / ( float_abs - ( __at_cell w to n cell half ) y ) far
                            : f hard + + 1.0 * 30.0 * steep steep * 3.0 ( f_smoothstep 0.6 0.8 ( world_wetness w px pz ) )
                            ? & < deep FORD < steep 0.9 {
                                : f c + here * far ? > deep 0.02 * 9.0 hard hard
                                : f was ( vec_at [f] cost to )
                                ? | == was 0.0 < c was {
                                    ( vec_put [f] cost to c )
                                    ( vec_put [i] came to q )
                                    ( heap_push [_Reached] open @ _Reached { + c ( v3_len ( v3 - px . b2 x 0.0 - pz . b2 z ) ) to } less )
                                } {}
                            } {}
                        } {}
                        = k + k 1
                    }
                }
            }
            F → { ^ out }
        }
    }
    // from the goal back to the beginning, every second cell, and a little off the middle
    : ( Vec V3 ) knots ( vec_new [V3] )
    : V3 first ( __middle from cell half n )
    : V3 last ( __middle goal cell half n )
    // (the ends are joined to the squares they lie in, if one can go there)
    ? | > ( __deepest w . a x . a z . first x . first z ) FORD > ( __deepest w . last x . last z . b2 x . b2 z ) FORD { ^ out } {}
    ( vec_push [V3] knots b2 )
    ( vec_push [V3] knots last )
    : ~ i q ? == goal from from ( vec_at [i] came goal )
    : ~ i step 1
    ~ & >= q 0 != q from {
        : V3 c ( v3 - * cell + 0.5 # f % q n half 0.0 - * cell + 0.5 # f / q n half )
        // (by the water it keeps to the way that was found)
        : b shore < ( world_to_water w . c x . c z ) inland
        ? | shore == % step 2 0 {
            : f ox ( rand_between + . . w plan seed 7400 q -5.0 5.0 )
            : f oz ( rand_between + . . w plan seed 7500 q -5.0 5.0 )
            : V3 moved ( v3 + . c x ox 0.0 + . c z oz )
            ( vec_push [V3] knots ? shore c moved )
        } {}
        = step + step 1
        = q ( vec_at [i] came q )
    }
    ? != goal from { ( vec_push [V3] knots first ) } {}
    ( vec_push [V3] knots a )
    : i m ( vec_len [V3] knots )
    : ~ i k 0
    ~ < k - m 1 {
        : V3 p0 ( vec_at [V3] knots ? > k 0 - k 1 0 )
        : V3 p1 ( vec_at [V3] knots k )
        : V3 p2 ( vec_at [V3] knots + k 1 )
        : V3 p3 ( vec_at [V3] knots ? < + k 2 m + k 2 - m 1 )
        : f long ( v3_dist p1 p2 )
        // (an end that is the middle of its square)
        ? < long 0.01 { = k + k 1 continue } {}
        : i parts ( _max_one # i / long 4.0 )
        : ~ i j 0
        // (where the curve would leave what was looked at and go through water, it goes straight)
        : ~ b dry T
        : ~ V3 was p1
        ~ <= j parts {
            : V3 q ( __between p0 p1 p2 p3 / # f j # f parts )
            ? > ( __deepest w . was x . was z . q x . q z ) FORD { = dry F } {}
            = was q
            = j + j 1
        }
        = j 0
        ~ < j parts { : f t / # f j # f parts ( vec_push [V3] out ? dry ( __between p0 p1 p2 p3 t ) ( v3_lerp p1 p2 t ) ) = j + j 1 }
        = k + k 1
    }
    ( vec_push [V3] out a )
    ^ out
}

// The deepest water on the straight way from one place to another, looked at every two metres.
@ __deepest World w f x0 f z0 f x1 f z1 → f {
    // (both ends, and no two places further apart than that)
    : i n + 1 # i / ( v3_len ( v3 - x1 x0 0.0 - z1 z0 ) ) 2.0
    : ~ f deep 0.0
    : ~ i k 0
    ~ <= k n { : f t / # f k # f n = deep ( f_max deep ( world_depth w ( f_lerp x0 x1 t ) ( f_lerp z0 z1 t ) ) ) = k + k 1 }
    ^ deep
}

@ __cell_of V3 p f cell f half i n → i {
    : i x # i ( f_clamp / + . p x half cell 2.0 # f - n 3 )
    : i z # i ( f_clamp / + . p z half cell 2.0 # f - n 3 )
    ^ + * z n x
}

// The middle of square q.
@ __middle i q f cell f half i n → V3 { ^ ( v3 - * cell + 0.5 # f % q n half 0.0 - * cell + 0.5 # f / q n half ) }

@ __at_cell World w i q i n f cell f half → f { ^ ( world_height w - * cell + 0.5 # f % q n half - * cell + 0.5 # f / q n half ) }

// Between p1 and p2, as Catmull and Rom go.
@ __between V3 p0 V3 p1 V3 p2 V3 p3 f t → V3 {
    : f t2 * t t
    : f t3 * t2 t
    : V3 a ( v3_scale p0 * 0.5 - * 2.0 t2 + t3 t )
    : V3 b2 ( v3_scale p1 * 0.5 + 2.0 - * 3.0 t3 * 5.0 t2 )
    : V3 c ( v3_scale p2 * 0.5 + t - * 4.0 t2 * 3.0 t3 )
    : V3 d ( v3_scale p3 * 0.5 - t3 t2 )
    ^ ( v3_add ( v3_add a b2 ) ( v3_add c d ) )
}

// The ground under the dwellings made level, as those did who built them.
@ places_level World w Places s → v {
    : i n . . w plan n
    : f cell ( plan_cell . w plan )
    : f half * 0.5 . . w plan size
    ~ p . s at {
        ? ?? . p kind { OldBoat → F _ → T } {
            : f y ( world_height w . p x . p z )
            : i cx # i / + . p x half cell
            : i cz # i / + . p z half cell
            // (so far that every place of the grid that bears the floor is level, however wide the grid)
            : f flat ( f_max 7.0 + 4.0 * 1.5 cell )
            : f out + flat ( f_max 5.0 cell )
            : i r + 2 # i / out cell
            : ~ i k 0
            ~ < k * + 1 * 2 r + 1 * 2 r {
                : i x + cx - % k + 1 * 2 r r
                : i z + cz - / k + 1 * 2 r r
                ? & & & >= x 0 >= z 0 < x n < z n {
                    : f far ( v3_len ( v3 - - * cell # f x half . p x 0.0 - - * cell # f z half . p z ) )
                    : f was # f ( vec_at [f32] . w land + * z n x )
                    ( vec_put [f32] . w land + * z n x # f32 ( f_lerp y was ( f_smoothstep flat out far ) ) )
                } {}
                = k + k 1
            }
        } {}
    }
}
