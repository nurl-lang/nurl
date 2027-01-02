// worldgen/road.nu — the one road there is: a forest road that comes in over the edge of the land, goes a few
// hundred metres and ends at a place to turn on.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `world.nu`
$ `places.nu`

// `line`: its middle from the edge of the land inwards, every four metres, y the height it is laid at; empty where
// there is no road. `wide`: how wide it is. `end` and `round`: the place to turn on, and how far that goes from its middle.
: Road { ( Vec V3 ) line f wide V3 end f round }

// How steep a road may be.
: f GRADE 0.10

// Where a road could be built: it keeps off water and mires, asks for little digging, and ends where the ground is
// level, 200 to 500 m inside. What is asked for is less the longer none is found.
@ road_into World w Places had → Road {
    : f half * 0.5 . . w plan size
    : i seed + . . w plan seed 7700
    : ~ Road o @ Road { ( vec_new [V3] ) 4.0 ( v3_zero ) 12.0 }
    ? < half 900.0 { ^ o } {}
    : ~ i k 0
    ~ < k 200000 {
        // (little by little at first)
        : f t / # f k 200000.0
        : f ease * 1.8 * t t
        : i q * 8 k
        : i side % # i ( rand_between seed q 0.0 3.999 ) 4
        : f along ( rand_between seed + q 1 * -0.80 half * 0.80 half )
        : f deep ( rand_between seed + q 2 210.0 490.0 )
        : V3 end ( __from_edge half side along deep )
        ? ( __bears_end w had end . o round ease ) {
            : V3 from ( __from_edge half side + along * + 170.0 * 260.0 ease ( rand_between seed + q 3 -1.0 1.0 ) 0.0 )
            : V3 bow ( __from_edge half side + along * + 110.0 * 260.0 ease ( rand_between seed + q 4 -1.0 1.0 ) * deep ( rand_between seed + q 5 0.35 0.65 ) )
            : ( Vec V3 ) line ( __laid w from bow end ease )
            ? > ( vec_len [V3] line ) 0 { = . o end ( vec_at [V3] line - ( vec_len [V3] line ) 1 ) = . o line line ^ o } {}
        } {}
        = k + k 1
    }
    ^ o
}

// A place by how far along a side of the land it is and how far inside.
@ __from_edge f half i side f along f deep → V3 {
    ^ ?? side { 0 → ( v3 along 0.0 - deep half ) 1 → ( v3 along 0.0 - half deep ) 2 → ( v3 - deep half 0.0 along ) _ → ( v3 - half deep 0.0 along ) }
}

@ __bears_end World w Places had V3 p f round f ease → b {
    ? > ( world_to_water w . p x . p z ) + round 10.0 {} { ^ F }
    ? < ( world_height w . p x . p z ) - . . w plan trees 30.0 {} { ^ F }
    ? < ( world_wetness w . p x . p z ) + 0.56 * 0.24 ease {} { ^ F }
    ? < ( _uneven w . p x . p z + round 2.0 ) + 0.06 * 0.24 ease {} { ^ F }
    ? < ( _uneven w . p x . p z * 0.5 round ) + 0.07 * 0.25 ease {} { ^ F }
    ~ h . had at { ? < ( v3_len ( v3 - . h x . p x 0.0 - . h z . p z ) ) 260.0 { ^ F } {} }
    ^ T
}

// The road along a bow from one end to the other at the heights it would be laid at, or nothing where it cannot be.
@ __laid World w V3 from V3 bow V3 end f ease → ( Vec V3 ) {
    : ( Vec V3 ) none ( vec_new [V3] )
    : i n ( _max_one # i / + ( v3_dist from bow ) ( v3_dist bow end ) 4.0 )
    : ~ ( Vec V3 ) line ( vec_new [V3] )
    : ~ ( Vec f ) high ( vec_new [f] )
    : ~ i k 0
    ~ <= k n {
        : f t / # f k # f n
        : V3 p ( v3_lerp ( v3_lerp from bow t ) ( v3_lerp bow end t ) t )
        ? & > ( world_to_water w . p x . p z ) 9.0 < ( world_wetness w . p x . p z ) + 0.62 * 0.22 ease {} { ^ none }
        ( vec_push [V3] line p )
        ( vec_push [f] high ( world_height w . p x . p z ) )
        = k + k 1
    }
    // what is laid is smoother than the land
    : ~ ( Vec f ) laid ( mem_dup high )
    : ~ i turn 0
    ~ < turn 3 {
        : ( Vec f ) was ( mem_dup laid )
        = k 0
        ~ <= k n {
            : ~ f sum 0.0
            : ~ i j -5
            ~ <= j 5 { = sum + sum ( vec_at [f] was ? < + k j 0 0 ? > + k j n n + k j ) = j + j 1 }
            ( vec_put [f] laid k / sum 11.0 )
            = k + k 1
        }
        = turn + turn 1
    }
    // (level where one turns, and never steeper than a road may be: from its end outwards)
    : f end_y ( vec_at [f] laid n )
    = k n
    ~ & >= k 0 < ( v3_dist ( vec_at [V3] line k ) end ) 15.0 { ( vec_put [f] laid k end_y ) = k - k 1 }
    = k - n 1
    ~ >= k 0 {
        : f most * GRADE ( v3_dist ( vec_at [V3] line k ) ( vec_at [V3] line + k 1 ) )
        : f y ( vec_at [f] laid + k 1 )
        ( vec_put [f] laid k ( f_clamp ( vec_at [f] laid k ) - y most + y most ) )
        = k - k 1
    }
    : f digs + 1.2 * 5.8 ease
    = k 0
    ~ <= k n {
        : f y ( vec_at [f] laid k )
        ? < ( float_abs - y ( vec_at [f] high k ) ) digs {} { ^ none }
        : V3 p ( vec_at [V3] line k )
        ? > k 0 {
            : V3 b2 ( vec_at [V3] line - k 1 )
            : f long ( v3_len ( v3 - . p x . b2 x 0.0 - . p z . b2 z ) )
            // (nor along a slope that it would have to be cut into)
            : V3 aside ( v3 / - . b2 z . p z long 0.0 / - . p x . b2 x long )
            ? < ( float_abs - ( world_height w + . p x * 8.0 . aside x + . p z * 8.0 . aside z ) ( world_height w - . p x * 8.0 . aside x - . p z * 8.0 . aside z ) ) * 16.0 + 0.20 * 0.55 ease {} { ^ none }
        } {}
        ( vec_put [V3] line k @ V3 { . p x y . p z } )
        = k + k 1
    }
    ^ line
}

// A point of a road, by its number and how far along its points it is.
: _Meets { i road i at }

// Each road has been laid at heights of its own. Where some have the very same point they come to lie at one height there,
// and each goes over to that within forty metres, or half of it where it is shorter.
@ roads_joined inout ( Vec Road ) roads → v {
    : ~ ( HashMap i i ) which ( map_new [i i] )
    : ~ ( Vec ( Vec _Meets ) ) places ( vec_new [( Vec _Meets )] )
    : ~ i r 0
    ~ < r ( vec_len [Road] roads ) {
        : ( Vec V3 ) line . ( vec_at [Road] roads r ) line
        : ~ i k 0
        ~ < k ( vec_len [V3] line ) {
            : V3 p ( vec_at [V3] line k )
            : i key + * # i ( float_round * 20.0 . p x ) 4194304 # i ( float_round * 20.0 . p z )
            ?? ( map_get [i i] which key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
                T at → { ( vec_push [_Meets] ( vec_at [( Vec _Meets )] places at ) @ _Meets { r k } ) }
                F → {
                    : ?i _o ( map_set [i i] which key ( vec_len [( Vec _Meets )] places ) \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
                    : ~ ( Vec _Meets ) one ( vec_new [_Meets] )
                    ( vec_push [_Meets] one @ _Meets { r k } )
                    ( vec_push [( Vec _Meets )] places one )
                }
            }
            = k + k 1
        }
        = r + r 1
    }
    // (some turns, for what is moved at one meeting may be a little off at the next)
    : ~ i turn 0
    ~ < turn 4 {
        ~ here places {
            ? > ( vec_len [_Meets] here ) 1 {
                : ~ f sum 0.0
                ~ m here { = sum + sum . ( vec_at [V3] . ( vec_at [Road] roads . m road ) line . m at ) y }
                : f mean / sum # f ( vec_len [_Meets] here )
                ~ m here { ( __brought_to roads . m road . m at mean ) }
            } {}
        }
        = turn + turn 1
    }
}

// A road brought to a height at one of its points, and less and less of that away from there.
@ __brought_to inout ( Vec Road ) roads i r i at f y → v {
    : Road o ( vec_at [Road] roads r )
    : ~ ( Vec V3 ) line ( mem_dup . o line )
    : i n ( vec_len [V3] line )
    : f by - y . ( vec_at [V3] line at ) y
    ? < ( float_abs by ) 0.001 { ^ } {}
    : ~ i side 0
    ~ < side 2 {
        : i s2 ? == side 0 1 -1
        : ~ f whole 0.0
        : ~ i k at
        ~ & >= + k s2 0 < + k s2 n { = whole + whole ( __flat_far ( vec_at [V3] line k ) ( vec_at [V3] line + k s2 ) ) = k + k s2 }
        : f long ( f_max 0.01 ( f_min 40.0 ? & > at 0 < at - n 1 * 0.9 whole * 0.5 whole ) )
        : ~ f far 0.0
        = k + at s2
        ~ & >= k 0 < k n {
            = far + far ( __flat_far ( vec_at [V3] line k ) ( vec_at [V3] line - k s2 ) )
            : f share ( f_smoothstep long 0.0 far )
            : V3 p ( vec_at [V3] line k )
            ( vec_put [V3] line k @ V3 { . p x + . p y * share by . p z } )
            = k + k s2
        }
        = side + side 1
    }
    : V3 p ( vec_at [V3] line at )
    ( vec_put [V3] line at @ V3 { . p x y . p z } )
    ( vec_put [Road] roads r @ Road { line . o wide . o end . o round } )
}

@ __flat_far V3 a V3 b2 → f { ^ ( float_sqrt + * - . a x . b2 x - . a x . b2 x * - . a z . b2 z - . a z . b2 z ) }

// The ground under a road made even, as those did who built it.
@ road_level World w Road r → v { : ~ ( Vec Road ) one ( vec_new [Road] ) ( vec_push [Road] one ( mem_dup r ) ) ( roads_level w one ) }

// …under all roads of a land at once: where they meet, the nearest counts.
@ roads_level World w ( Vec Road ) roads → v {
    : i n . . w plan n
    : f cell ( plan_cell . w plan )
    : f half * 0.5 . . w plan size
    // how far each place is from the edge of what has to be even, as a share of the bank beyond, and how high the road is
    // there
    : ~ ( Vec f32 ) share ( vec_with_cap [f32] * n n )
    : ~ ( Vec f32 ) high ( vec_zeroed [f32] * n n )
    ~ < ( vec_len [f32] share ) * n n { ( vec_push [f32] share # f32 1.0 ) }
    ~ r roads {
        : i m ( vec_len [V3] . r line )
        // (where no road was found there is no place to turn on either)
        ? < m 2 { continue } {}
        // (so far that every place of the grid that bears it is even)
        : f flat + + * 0.5 . r wide 0.8 * 0.75 cell
        : f bank ? > . r round 0.0 7.0 4.0
        : ~ i k 1
        ~ < k m {
            : V3 a ( vec_at [V3] . r line - k 1 )
            : V3 b2 ( vec_at [V3] . r line k )
            : V3 d ( v3_sub b2 a )
            : f room + flat bank
            : i x0 ( __grid_at - ( f_min . a x . b2 x ) room cell half n )
            : i x1 ( __grid_at + ( f_max . a x . b2 x ) + room cell cell half n )
            : i z1 ( __grid_at + ( f_max . a z . b2 z ) + room cell cell half n )
            : ~ i j ( __grid_at - ( f_min . a z . b2 z ) room cell half n )
            ~ <= j z1 {
                : ~ i i0 x0
                ~ <= i0 x1 {
                    : f x - * cell # f i0 half
                    : f z - * cell # f j half
                    : f t ( f_clamp / + * - x . a x . d x * - z . a z . d z ( f_max + * . d x . d x * . d z . d z 1.0e-9 ) 0.0 1.0 )
                    ( __nearer share high + * j n i0 / - ( v3_len ( v3 - x + . a x * t . d x 0.0 - z + . a z * t . d z ) ) flat bank + . a y * t . d y )
                    = i0 + i0 1
                }
                = j + j 1
            }
            = k + k 1
        }
        // the place to turn on lies at the height of the road's end, which the road comes to before it gets there
        ? > . r round 0.0 {
            : f room + + . r round flat bank
            : i x0 ( __grid_at - . . r end x room cell half n )
            : i x1 ( __grid_at + . . r end x + room cell cell half n )
            : i z1 ( __grid_at + . . r end z + room cell cell half n )
            : ~ i j ( __grid_at - . . r end z room cell half n )
            ~ <= j z1 {
                : ~ i i0 x0
                ~ <= i0 x1 {
                    : f far ( v3_len ( v3 - - * cell # f i0 half . . r end x 0.0 - - * cell # f j half . . r end z ) )
                    ( __nearer share high + * j n i0 / - - far . r round * 0.75 cell bank . . r end y )
                    = i0 + i0 1
                }
                = j + j 1
            }
        } {}
    }
    : ~ i k 0
    ~ < k * n n {
        : f s2 # f ( vec_at [f32] share k )
        ? < s2 1.0 {
            : f was # f ( vec_at [f32] . w land k )
            : f now ( f_lerp # f ( vec_at [f32] high k ) was ( f_smoothstep 0.0 1.0 s2 ) )
            ( vec_put [f32] . w land k # f32 now )
            // (where it is dry, the water that is thought of under the ground stays under it)
            : f wet # f ( vec_at [f32] . w water k )
            ? < wet was { ( vec_put [f32] . w water k # f32 ( f_min wet - now 4.0 ) ) } {}
        } {}
        = k + k 1
    }
}

// A place takes the height of the road that it is nearest to.
@ __nearer inout ( Vec f32 ) share inout ( Vec f32 ) high i k f s2 f y → v {
    ? < s2 # f ( vec_at [f32] share k ) { ( vec_put [f32] share k # f32 s2 ) ( vec_put [f32] high k # f32 y ) } {}
}

@ __grid_at f a f cell f half i n → i { ^ # i ( f_clamp / + a half cell 0.0 # f - n 1 ) }

// A road along a line that is given, `wide` metres wide, smooth where the land is uneven; it ends where it ends.
@ road_along World w ( Vec V3 ) way f wide → Road {
    : i n ( vec_len [V3] way )
    : ~ ( Vec V3 ) line ( vec_with_cap [V3] n )
    : ~ i k 0
    ~ < k n {
        : ~ f sum 0.0
        : ~ f all 0.0
        : ~ i j -4
        ~ <= j 4 {
            : i q + k j
            ? & >= q 0 < q n { : V3 p ( vec_at [V3] way q ) : f share - 5.0 # f ? < j 0 - 0 j j = sum + sum * share ( world_surface w . p x . p z ) = all + all share } {}
            = j + j 1
        }
        : V3 p ( vec_at [V3] way k )
        ( vec_push [V3] line @ V3 { . p x + / sum all 0.15 . p z } )
        = k + k 1
    }
    ^ @ Road { line wide ? > n 0 ( vec_at [V3] line - n 1 ) ( v3_zero ) 0.0 }
}
