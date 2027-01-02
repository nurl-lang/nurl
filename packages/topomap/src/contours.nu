// topomap/contours.nu — the contours of a map as lines one place wide, whole again where names, roads and cliffs cut
// them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/heap.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `ink.nu`

// Eight places round one, in turn; the even ones share a side with it.
@ _dx i k → i { ^ ?? & k 7 { 0 → 1 1 → 1 2 → 0 3 → -1 4 → -1 5 → -1 6 → 0 _ → 1 } }

@ _dy i k → i { ^ ?? & k 7 { 0 → 0 1 → 1 2 → 1 3 → 1 4 → 0 5 → -1 6 → -1 _ → -1 } }

@ _in i w i h i x i y → b { ^ & & >= x 0 >= y 0 & < x w < y h }

// `on`: 1 where a contour runs, 2 where one was made whole; `gaps`: how many were, `loose`: how many ends are left.
: MapContours { i w i h ( Vec u ) on i gaps i loose }

// Which of the eight places round one are on: a bit for each, as they come in turn.
@ _ring ( Vec u ) on i w i q → i {
    : ~ i bits 0
    : ~ i k 0
    ~ < k 8 { ? > # i ( vec_at [u] on + + q * w ( _dy k ) ( _dx k ) ) 0 { = bits | bits << 1 k } {} = k + k 1 }
    ^ bits
}

@ _many i ring → i { : ~ i n 0 : ~ i k 0 ~ < k 8 { = n + n & 1 >> ring k = k + k 1 } ^ n }

// How often one comes from a place that is off to one that is on, going round: as many lines meet there.
@ _turns i ring → i { : ~ i n 0 : ~ i k 0 ~ < k 8 { ? & == 0 & 1 >> ring k == 1 & 1 >> ring & 7 + k 1 { = n + n 1 } {} = k + k 1 } ^ n }

// Where there is enough of an ink, made as thin as a line can be (after Zhang and Suen).
@ _thinned MapInks o i ink f least → ( Vec u ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( vec_zeroed [u] * w h )
    : ~ i k 0
    ~ < k * w h {
        ? & == # i ( vec_at [u] . o ink k ) ink > # f ( vec_at [f32] . o much k ) least { ( vec_put [u] on k # u 1 ) } {}
        = k + k 1
    }
    : ~ b more T
    : ~ i turn 0
    ~ & more < turn 24 {
        = more F
        : ~ i half 0
        ~ < half 2 {
            : ~ ( Vec i ) gone ( vec_new [i] )
            : ~ i y 1
            ~ < y - h 1 {
                : ~ i x 1
                ~ < x - w 1 {
                    : i q + * y w x
                    ? == # i ( vec_at [u] on q ) 1 {
                        // (a place that is an end, or holds two together, stays)
                        : i ring ( _ring on w q )
                        : i many ( _many ring )
                        : b side ? == half 0 & != 69 & ring 69 != 21 & ring 21 & != 81 & ring 81 != 84 & ring 84
                        ? & & & >= many 2 <= many 6 == ( _turns ring ) 1 side { ( vec_push [i] gone q ) } {}
                    } {}
                    = x + x 1
                }
                = y + y 1
            }
            ~ q gone { ( vec_put [u] on q # u 0 ) = more T }
            = half + half 1
        }
        = turn + turn 1
    }
    // (the rim of the picture stays free: every place inside has eight round it)
    = k 0
    ~ < k w { ( vec_put [u] on k # u 0 ) ( vec_put [u] on + * w - h 1 k # u 0 ) = k + k 1 }
    = k 0
    ~ < k h { ( vec_put [u] on * k w # u 0 ) ( vec_put [u] on + * k w - w 1 # u 0 ) = k + k 1 }
    ^ on
}

// Where a line ends, and which way it was going.
: _End { i x i y f dx f dy b used }

: _Reach { f cost i at }

// A way across a gap: from one end to the other, what it costs and the places on it.
: _Bridge { f cost i a i b ( Vec i ) way }

// The places of the line piece that `q` lies on, each taken off `left`.
@ __piece ( Vec u ) left i w i q → ( Vec i ) {
    : ~ ( Vec i ) all ( vec_new [i] )
    ( vec_push [i] all q )
    ( vec_put [u] left q # u 0 )
    : ~ i k 0
    ~ < k ( vec_len [i] all ) {
        : i c ( vec_at [i] all k )
        : ~ i d 0
        ~ < d 8 {
            : i n + + c * w ( _dy d ) ( _dx d )
            ? > # i ( vec_at [u] left n ) 0 { ( vec_put [u] left n # u 0 ) ( vec_push [i] all n ) } {}
            = d + d 1
        }
        = k + k 1
    }
    ^ all
}

// Off goes what is no contour: specks, short hairs that thinning leaves, the dashes of half contours, and figures.
@ __cleaned inout ( Vec u ) on i w i h → v {
    // hairs: from an end to where three lines meet, if that is near
    : ~ i k w
    ~ < k * w - h 1 {
        ? & == # i ( vec_at [u] on k ) 1 == ( _turns ( _ring on w k ) ) 1 {
            : ~ ( Vec i ) way ( vec_new [i] )
            : ~ i at k
            : ~ i from -1
            : ~ b going T
            : ~ b hair F
            ~ going {
                ( vec_push [i] way at )
                : i turns ( _turns ( _ring on w at ) )
                ? >= turns 3 { = hair T = going F } {
                    : ~ i next -1
                    : ~ i d 0
                    // (sides before corners, or a step goes round one)
                    ~ < d 8 {
                        : i e % + * 2 d / d 4 8
                        : i n + + at * w ( _dy e ) ( _dx e )
                        ? & & & < next 0 == # i ( vec_at [u] on n ) 1 != n from ! ( __has way n ) { = next n } {}
                        = d + d 1
                    }
                    ? | < next 0 >= ( vec_len [i] way ) 7 { = going F } { = from at = at next }
                }
            }
            ? hair { : ~ i j 0 ~ < j - ( vec_len [i] way ) 1 { ( vec_put [u] on ( vec_at [i] way j ) # u 0 ) = j + j 1 } } {}
        } {}
        = k + k 1
    }
    // pieces: how long, and how wide their box is
    : ~ ( Vec u ) left ( mem_dup on )
    = k w
    ~ < k * w - h 1 {
        ? > # i ( vec_at [u] left k ) 0 {
            : ( Vec i ) piece ( __piece left w k )
            : i long ( vec_len [i] piece )
            : ~ i ends 0
            : ~ i x0 w
            : ~ i x1 0
            : ~ i y0 h
            : ~ i y1 0
            ~ q piece {
                ? == ( _turns ( _ring on w q ) ) 1 { = ends + ends 1 } {}
                = x0 ( __less x0 % q w ) = x1 ( __more x1 % q w ) = y0 ( __less y0 / q w ) = y1 ( __more y1 / q w )
            }
            : i wide ( __more - x1 x0 - y1 y0 )
            ? | < long 6 & > ends 0 < wide 34 { ~ q piece { ( vec_put [u] on q # u 0 ) } } {}
        } {}
        = k + k 1
    }
}

@ __less i a i b → i { ^ ? < a b a b }

@ __more i a i b → i { ^ ? > a b a b }

@ __has ( Vec i ) v i x → b { ~ y v { ? == y x { ^ T } {} } ^ F }

// Off goes what a line does not need to hang together: places in the crook of a step, which look like ends.
@ _trimmed inout ( Vec u ) on i w i h → v {
    : ~ b more T
    ~ more {
        = more F
        : ~ i k w
        ~ < k * w - h 1 {
            ? & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 {
                : i ring ( _ring on w k )
                ? & == ( _turns ring ) 1 > ( _many ring ) 1 { ( vec_put [u] on k # u 0 ) = more T } {}
            } {}
            = k + k 1
        }
    }
}

// The ends there are, with the way each line was going in its last ten places.
@ _ends ( Vec u ) on i w i h → ( Vec _End ) {
    : ~ ( Vec _End ) all ( vec_new [_End] )
    : ~ i k w
    ~ < k * w - h 1 {
        ? & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 {
            : i ring ( _ring on w k )
            ? | == ( _turns ring ) 1 == ring 0 {
                : ~ ( Vec i ) way ( vec_new [i] )
                : ~ i at k
                : ~ b going T
                ~ going {
                    ( vec_push [i] way at )
                    : ~ i next -1
                    : ~ i d 0
                    ~ < d 8 {
                        : i e % + * 2 d / d 4 8
                        : i x + % at w ( _dx e )
                        : i y + / at w ( _dy e )
                        ? & & < next 0 ( _in w h x y ) > x 0 { : i n + * y w x ? & > # i ( vec_at [u] on n ) 0 ! ( __has way n ) { = next n } {} } {}
                        = d + d 1
                    }
                    ? | < next 0 > ( vec_len [i] way ) 10 { = going F } { = at next }
                }
                : f dx # f - % k w % at w
                : f dy # f - / k w / at w
                : f long ( f_max 1.0e-9 ( float_sqrt + * dx dx * dy dy ) )
                ( vec_push [_End] all @ _End { % k w / k w / dx long / dy long F } )
            } {}
        } {}
        = k + k 1
    }
    ^ all
}

// What a step onto each place costs for a line that is being made whole: little under ink that hides contours, more
// where the map is bare and would show one; through open water there is no way.
@ __toll MapInks o → ( Vec f32 ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec f32 ) cost ( vec_with_cap [f32] * w h )
    : ~ i k 0
    ~ < k * w h { ( vec_push [f32] cost # f32 ? == # i ( vec_at [u] . o ground k ) GROUND_WATER 9.0 1.25 ) = k + k 1 }
    = k 0
    ~ < k * w h {
        : i ink # i ( vec_at [u] . o ink k )
        ? > # f ( vec_at [f32] . o much k ) 0.35 {
            ? & != ink INK_CONTOUR != ink INK_HATCH {
                : i x % k w
                : i y / k w
                : ~ i j -2
                ~ <= j 2 {
                    : ~ i i0 -2
                    ~ <= i0 2 { ? ( _in w h + x i0 + y j ) { : i q + * + y j w + x i0 ? > # f ( vec_at [f32] cost q ) 0.5 { ( vec_put [f32] cost q # f32 0.5 ) } {} } {} = i0 + i0 1 }
                    = j + j 1
                }
            } { ? == ink INK_CONTOUR { ( vec_put [f32] cost k # f32 0.35 ) } {} }
        } {}
        = k + k 1
    }
    // (water stays what it is, but for what is written on it)
    = k 0
    ~ < k * w h { ? == # i ( vec_at [u] . o ground k ) GROUND_WATER { ( vec_put [f32] cost k # f32 9.0 ) } {} = k + k 1 }
    ^ cost
}

// The cheapest ways from end `a` to other ends that cost no more than `most`.
@ __reaches ( Vec u ) on ( Vec f32 ) toll i w i h ( Vec _End ) ends ( Vec i32 ) whose i a f most inout ( Vec _Bridge ) out → v {
    : _End e ( vec_at [_End] ends a )
    : i r 62
    : i side + 1 * 2 r
    : ~ ( Vec f32 ) cost ( vec_with_cap [f32] * side side )
    : ~ ( Vec i ) came ( vec_with_cap [i] * side side )
    : ~ i k 0
    ~ < k * side side { ( vec_push [f32] cost # f32 1.0e9 ) ( vec_push [i] came -1 ) = k + k 1 }
    : ( Heap _Reach ) open ( heap_new [_Reach] )
    : ( @ i _Reach _Reach ) less \ _Reach p _Reach q → i { ^ ? < . p cost . q cost -1 ? > . p cost . q cost 1 0 }
    : i start + * r side r
    ( vec_put [f32] cost start # f32 0.0 )
    ( heap_push [_Reach] open @ _Reach { 0.0 start } less )
    : ~ b going T
    ~ going {
        ?? ( heap_pop [_Reach] open less ) {
            F → { = going F }
            T p → {
                : i cx % . p at side
                : i cy / . p at side
                : f here # f ( vec_at [f32] cost . p at )
                ? & <= . p cost + here 1.0e-4 <= here most {
                    : i gx + . e x - cx r
                    : i gy + . e y - cy r
                    : i own + * gy w gx
                    : i other # i ( vec_at [i32] whose own )
                    ? & > other 0 != - other 1 a {
                        // another end: does it look this way?
                        : _End b2 ( vec_at [_End] ends - other 1 )
                        : f ux # f - gx . e x
                        : f uy # f - gy . e y
                        : f long ( f_max 1.0e-9 ( float_sqrt + * ux ux * uy uy ) )
                        : f meets / + * ux . b2 dx * uy . b2 dy long
                        : f leaves / + * ux . e dx * uy . e dy long
                        // (near by, where a few places tell little of the way, it counts for less)
                        : f sure ( f_smoothstep 1.0 7.0 long )
                        : f all + here * sure + * 7.0 + 1.0 meets * 5.0 - 1.0 leaves
                        ? & < all most > - other 1 a {
                            : ~ ( Vec i ) way ( vec_new [i] )
                            : ~ i q . p at
                            ~ >= q 0 { ( vec_push [i] way + * + . e y - / q side r w + . e x - % q side r ) = q ( vec_at [i] came q ) }
                            ( vec_push [_Bridge] out @ _Bridge { all a - other 1 way } )
                        } {}
                    } {
                        : ~ i d 0
                        ~ < d 8 {
                            : i nx + cx ( _dx d )
                            : i ny + cy ( _dy d )
                            : i wx + gx ( _dx d )
                            : i wy + gy ( _dy d )
                            ? & & & ( _in side side nx ny ) & > wx 0 > wy 0 & < wx - w 1 < wy - h 1 T {
                                : i g + * wy w wx
                                ? & < # f ( vec_at [f32] toll g ) 8.0 | == # i ( vec_at [u] on g ) 0 > # i ( vec_at [i32] whose g ) 0 {
                                    : f fx # f - nx r
                                    : f fy # f - ny r
                                    : f far ( f_max 1.0 ( float_sqrt + * fx fx * fy fy ) )
                                    : f turn - 1.0 / + * fx . e dx * fy . e dy far
                                    : f step * ? == & d 1 0 1.0 1.4142135624 * # f ( vec_at [f32] toll g ) + 1.0 * ( f_smoothstep 11.0 2.0 far ) * 1.2 turn
                                    : f c + here step
                                    : i n + * ny side nx
                                    ? < c # f ( vec_at [f32] cost n ) { ( vec_put [f32] cost n # f32 c ) ( vec_put [i] came n . p at ) ( heap_push [_Reach] open @ _Reach { c n } less ) } {}
                                } {}
                            } {}
                            = d + d 1
                        }
                    }
                } {}
            }
        }
    }
}

// So many ends are looked at to find which belong together.
: i ENDS_MOST 24000

// The contours of a map.
@ contours_of MapInks o → MapContours {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( _thinned o INK_CONTOUR 0.46 )
    ( __cleaned on w h )
    : ( Vec f32 ) toll ( __toll o )
    : ~ i gaps 0
    : ~ i round 0
    // (a sheet has some thousand ends, where names and roads cut contours; what has more is not made whole)
    ~ < round 4 {
        : f most ?? round { 0 → 7.0 1 → 16.0 2 → 32.0 _ → 52.0 }
        ( _trimmed on w h )
        : ~ ( Vec _End ) ends ( _ends on w h )
        ? > ( vec_len [_End] ends ) ENDS_MOST { = round 4 continue } {}
        : ~ ( Vec i32 ) whose ( vec_zeroed [i32] * w h )
        : ~ i k 0
        ~ < k ( vec_len [_End] ends ) {
            : _End e ( vec_at [_End] ends k )
            // (one that is at the edge of the sheet goes over it)
            ? | | < . e x 5 < . e y 5 | > . e x - w 6 > . e y - h 6 { ( __over_edge on w h e ) } { ( vec_put [i32] whose + * . e y w . e x # i32 + k 1 ) }
            = k + k 1
        }
        : ~ ( Vec _Bridge ) all ( vec_new [_Bridge] )
        = k 0
        ~ < k ( vec_len [_End] ends ) {
            : _End e ( vec_at [_End] ends k )
            ? > # i ( vec_at [i32] whose + * . e y w . e x ) 0 { ( __reaches on toll w h ends whose k most all ) } {}
            = k + k 1
        }
        ( sort_by [_Bridge] all \ _Bridge p _Bridge q → i { ^ ? < . p cost . q cost -1 ? > . p cost . q cost 1 0 } )
        : ~ ( Vec u ) used ( vec_zeroed [u] + 1 ( vec_len [_End] ends ) )
        ~ b2 all {
            ? & == # i ( vec_at [u] used . b2 a ) 0 == # i ( vec_at [u] used . b2 b ) 0 {
                // (nor over a line that was made whole since)
                : i n ( vec_len [i] . b2 way )
                : ~ b free T
                : ~ i j 1
                ~ < j - n 1 { ? > # i ( vec_at [u] on ( vec_at [i] . b2 way j ) ) 0 { = free F } {} = j + j 1 }
                ? free {
                    = j 1
                    ~ < j - n 1 { ( vec_put [u] on ( vec_at [i] . b2 way j ) # u 2 ) = j + j 1 }
                    ( vec_put [u] used . b2 a # u 1 )
                    ( vec_put [u] used . b2 b # u 1 )
                    = gaps + gaps 1
                } {}
            } {}
        }
        = round + round 1
    }
    ( _trimmed on w h )
    : ( Vec _End ) left ( _ends on w h )
    : ~ i loose 0
    ~ e left { ? | | < . e x 3 < . e y 3 | > . e x - w 4 > . e y - h 4 {} { = loose + loose 1 ( vec_put [u] on + * . e y w . e x # u 3 ) } }
    ^ @ MapContours { w h on gaps loose }
}

@ __over_edge inout ( Vec u ) on i w i h _End e → v {
    : ~ i x . e x
    : ~ i y . e y
    : ~ i k 0
    ~ & < k 6 & & > x 0 > y 0 & < x - w 1 < y - h 1 {
        ( vec_put [u] on + * y w x # u 2 )
        // (the nearest edge)
        ? <= ( __less x - - w 1 x ) ( __less y - - h 1 y ) { = x ? < * 2 x w - x 1 + x 1 } { = y ? < * 2 y h - y 1 + y 1 }
        = k + k 1
    }
    ( vec_put [u] on + * y w x # u 2 )
}
