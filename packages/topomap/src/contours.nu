// topomap/contours.nu — the contours of a map as lines one place wide.
//
// Names, roads and cliffs cut contours, and where they run close together their ink is one. So a contour is here so many
// pieces, each of its own, and which ends seem to belong together is told with them: but not that they do, for that is
// known only when the height of all is.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/heap.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `ink.nu`
$ `thin.nu`
$ `cliffs.nu`

// A piece of a contour: how long it is and how wide its ink, in dots; `whole`: the first of all pieces that seem to be one
// contour with it, and `ring`: whether those go round without an end.
: MapLine { i long f wide b ring i whole }

// Two pieces that seem to be one, over a gap: what the way across costs, and its places.
: MapJoin { i a i b f cost ( Vec i ) way }

// `of`: the piece that each place belongs to, -1 where there is none, -2 on a line too short to tell anything and -3 on a
// cliff.
: MapContours { i w i h ( Vec i32 ) of ( Vec MapLine ) lines ( Vec MapJoin ) joins }

// Where the contours' ink is thicker than on both sides of it: the middle of each line, and where lines run side by side,
// of each of them.
@ _crests MapInks o → ( Vec u ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec f32 ) ink ( vec_with_cap [f32] * w h )
    : ~ i k 0
    ~ < k * w h { ( vec_push [f32] ink ? == # i ( vec_at [u] . o ink k ) INK_CONTOUR ( vec_at [f32] . o much k ) # f32 0.0 ) = k + k 1 }
    // (so soft that a thick line has one middle)
    : ( Vec f32 ) soft ( __softened ( __softened ink w h ) w h )
    : ( Slice f32 ) v ( slice_from_vec [f32] soft )
    : ~ ( Vec u ) on ( vec_zeroed [u] * w h )
    : ~ i y 2
    ~ < y - h 2 {
        : ~ i x 2
        ~ < x - w 2 {
            : i q + * y w x
            : f c # f ( slice_at [f32] v q )
            ? > c 0.20 {
                : f l # f ( slice_at [f32] v - q 1 )
                : f r # f ( slice_at [f32] v + q 1 )
                : f u0 # f ( slice_at [f32] v - q w )
                : f d # f ( slice_at [f32] v + q w )
                : f xx - + l r * 2.0 c
                : f yy - + u0 d * 2.0 c
                : f xy * 0.25 - + # f ( slice_at [f32] v + + q w 1 ) # f ( slice_at [f32] v - - q w 1 ) + # f ( slice_at [f32] v - + q w 1 ) # f ( slice_at [f32] v + - q w 1 )
                // the way in which it falls off the fastest, and how fast it does
                : f half * 0.5 - xx yy
                : f root ( float_sqrt + * half half * xy xy )
                : f falls - * 0.5 + xx yy root
                : f nx ? < ( float_abs xy ) 1.0e-9 ? < xx yy 1.0 0.0 xy
                : f ny ? < ( float_abs xy ) 1.0e-9 ? < xx yy 0.0 1.0 - falls xx
                : f long ( f_max 1.0e-9 ( float_sqrt + * nx nx * ny ny ) )
                ? < falls -0.012 {
                    : f ax / nx long
                    : f ay / ny long
                    : f here ( __between_places v w x y ax ay )
                    : f there ( __between_places v w x y - 0.0 ax - 0.0 ay )
                    ? & >= c here > c there { ( vec_put [u] on q # u 1 ) } {}
                } {}
            } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ ( _thin on w h )
}

@ __between_places ( Slice f32 ) v i w i x i y f dx f dy → f {
    : f fx + # f x dx
    : f fy + # f y dy
    : i x0 # i fx
    : i y0 # i fy
    : f a - fx # f x0
    : i q + * y0 w x0
    ^ ( f_lerp ( f_lerp # f ( slice_at [f32] v q ) # f ( slice_at [f32] v + q 1 ) a ) ( f_lerp # f ( slice_at [f32] v + q w ) # f ( slice_at [f32] v + + q w 1 ) a ) - fy # f y0 )
}

// Each place with a quarter of both its neighbours, along and then down.
@ __softened ( Vec f32 ) v0 i w i h → ( Vec f32 ) {
    : ~ ( Vec f32 ) a ( mem_dup v0 )
    : ( Slice f32 ) v ( slice_from_vec [f32] v0 )
    : ( Slice f32 ) s ( slice_from_vec [f32] a )
    : ~ i k 1
    ~ < k - * w h 1 { ( slice_put [f32] s k # f32 + * 0.5 # f ( slice_at [f32] v k ) * 0.25 + # f ( slice_at [f32] v - k 1 ) # f ( slice_at [f32] v + k 1 ) ) = k + k 1 }
    : ~ ( Vec f32 ) b ( mem_dup a )
    : ( Slice f32 ) t ( slice_from_vec [f32] b )
    = k w
    ~ < k - * w h w { ( slice_put [f32] t k # f32 + * 0.5 # f ( slice_at [f32] s k ) * 0.25 + # f ( slice_at [f32] s - k w ) # f ( slice_at [f32] s + k w ) ) = k + k 1 }
    ^ b
}

// Where a piece ends, and which way it was going.
: _End { i x i y f dx f dy i line }

: _Reach { f cost i at }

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
@ __cleaned inout ( Vec u ) on i w i h i fine → v {
    ( _shaved on w h + 1 * 6 fine )
    // pieces: how long, and how wide their box is
    : ~ ( Vec u ) left ( mem_dup on )
    : ~ i k w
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
            ? | < long * 6 fine & > ends 0 < wide * 34 fine { ~ q piece { ( vec_put [u] on q # u 0 ) } } {}
        } {}
        = k + k 1
    }
}

@ __less i a i b → i { ^ ? < a b a b }

@ __more i a i b → i { ^ ? > a b a b }

// Which way the end of a piece looks that begins there and goes on through `places`.
@ __end_of ( Vec i ) places i w b last i line → _End {
    : i n ( vec_len [i] places )
    : i far ( __less 16 - n 1 )
    : i k ( vec_at [i] places ? last - n 1 0 )
    : i at ( vec_at [i] places ? last - - n 1 far far )
    : f dx # f - % k w % at w
    : f dy # f - / k w / at w
    : f long ( f_max 1.0e-9 ( float_sqrt + * dx dx * dy dy ) )
    ^ @ _End { % k w / k w / dx long / dy long line }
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

// What is used for every search of a way, so that none has to be made anew: which search reached a place last, at what
// cost and from where.
: _Field { ( Vec i32 ) when ( Vec f32 ) cost ( Vec i32 ) came }

// A sheet by dots, for the search of ways: `toll`: what a step onto each costs, and `whose`: which end is there, by its
// number and one, or 0, or -1 where a line stands in the way.
: _Ground { i w i h ( Vec f32 ) toll ( Vec i32 ) whose }

// The cheapest ways from end `a` to other ends that cost no more than `most`, all by dots.
@ __reaches _Ground g0 ( Vec _End ) ends i a f most i fine inout _Field field inout ( Vec MapJoin ) out → v {
    : i w . g0 w
    : i h . g0 h
    : _End e0 ( vec_at [_End] ends a )
    : _End e @ _End { / . e0 x fine / . e0 y fine . e0 dx . e0 dy . e0 line }
    : ( Heap _Reach ) open ( heap_new [_Reach] )
    : ( @ i _Reach _Reach ) less \ _Reach p _Reach q → i { ^ ? < . p cost . q cost -1 ? > . p cost . q cost 1 0 }
    : i start + * . e y w . e x
    : i now + a 1
    ( vec_put [i32] . field when start # i32 now )
    ( vec_put [f32] . field cost start # f32 0.0 )
    ( vec_put [i32] . field came start # i32 -1 )
    ( heap_push [_Reach] open @ _Reach { 0.0 start } less )
    : ~ b going T
    ~ going {
        ?? ( heap_pop [_Reach] open less ) {
            F → { = going F }
            T p → {
                : f here # f ( vec_at [f32] . field cost . p at )
                ? <= . p cost + here 1.0e-4 {
                    : i gx % . p at w
                    : i gy / . p at w
                    : i other # i ( vec_at [i32] . g0 whose . p at )
                    ? & > other 0 != - other 1 a {
                        // another end: does it look this way?
                        : _End b2 ( vec_at [_End] ends - other 1 )
                        : f ux # f - . b2 x . e0 x
                        : f uy # f - . b2 y . e0 y
                        : f long ( f_max 1.0e-9 ( float_sqrt + * ux ux * uy uy ) )
                        : f meets / + * ux . b2 dx * uy . b2 dy long
                        : f leaves / + * ux . e dx * uy . e dy long
                        // (near by, where a few places tell little of the way, it counts for less)
                        : f sure ( f_smoothstep # f fine * 7.0 # f fine long )
                        // (and two that came the same way do not belong together, however near they end)
                        : f alike + * . e dx . b2 dx * . e dy . b2 dy
                        : f all + + here * sure + * 7.0 + 1.0 meets * 5.0 - 1.0 leaves * 40.0 ( f_smoothstep 0.0 0.8 alike )
                        ? & < all most > - other 1 a {
                            : ~ ( Vec i ) way ( vec_new [i] )
                            : ~ i q . p at
                            ~ >= q 0 { ( vec_push [i] way q ) = q # i ( vec_at [i32] . field came q ) }
                            ( vec_push [MapJoin] out @ MapJoin { a - other 1 all way } )
                        } {}
                    } {
                        : ~ i d 0
                        ~ < d 8 {
                            : i wx + gx ( _dx d )
                            : i wy + gy ( _dy d )
                            ? & & > wx 0 > wy 0 & < wx - w 1 < wy - h 1 {
                                : i g + * wy w wx
                                ? & < # f ( vec_at [f32] . g0 toll g ) 8.0 >= # i ( vec_at [i32] . g0 whose g ) 0 {
                                    : f fx # f - wx . e x
                                    : f fy # f - wy . e y
                                    : f far ( f_max 1.0 ( float_sqrt + * fx fx * fy fy ) )
                                    : f turn - 1.0 / + * fx . e dx * fy . e dy far
                                    : f step * ? == & d 1 0 1.0 1.4142135624 * # f ( vec_at [f32] . g0 toll g ) + 1.0 * ( f_smoothstep 11.0 2.0 far ) * 1.2 turn
                                    : f c + here step
                                    : b new != # i ( vec_at [i32] . field when g ) now
                                    ? & <= c most | new < c # f ( vec_at [f32] . field cost g ) {
                                        ( vec_put [i32] . field when g # i32 now )
                                        ( vec_put [f32] . field cost g # f32 c )
                                        ( vec_put [i32] . field came g # i32 . p at )
                                        ( heap_push [_Reach] open @ _Reach { c g } less )
                                    } {}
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

// How wide the ink of one line is round a place: where contours run so close that they are one line, it is as wide as all
// of them.
@ __ink_wide MapInks o ( Vec u ) on i k → f {
    : i x % k . o w
    : i y / k . o w
    : ~ f ink 0.0
    : ~ f line 0.0
    : i r * 3 . o fine
    : ~ i j - 0 r
    ~ <= j r {
        : ~ i i0 - 0 r
        ~ <= i0 r {
            ? ( _in . o w . o h + x i0 + y j ) {
                : i q + * + y j . o w + x i0
                ? == # i ( vec_at [u] . o ink q ) INK_CONTOUR { = ink + ink # f ( vec_at [f32] . o much q ) } {}
                ? > # i ( vec_at [u] on q ) 0 {
                    // (half a step to each place beside it on the line, and a step aslant is longer)
                    : i ring ? & & > + x i0 0 > + y j 0 & < + x i0 - . o w 1 < + y j - . o h 1 ( _ring on . o w q ) 0
                    = line + line ( f_max 0.5 + * 0.5 # f ( _many & ring 85 ) * 0.7071 # f ( _many ( __corners ring ) ) )
                } {}
            } {}
            = i0 + i0 1
        }
        = j + j 1
    }
    ^ / ink * # f . o fine ( f_max 1.0 line )
}

// The corners of a place's ring that no side beside them leads to.
@ __corners i ring → i {
    : ~ i o 0
    : ~ i k 1
    ~ < k 8 { ? & & == 1 & 1 >> ring k == 0 & 1 >> ring - k 1 == 0 & 1 >> ring & 7 + k 1 { = o | o << 1 k } {} = k + k 2 }
    ^ o
}

// The places of a sheet that lie along a way told in dots.
@ __dots_between ( Vec i ) way i gw i fine i w → ( Vec i ) {
    : ~ ( Vec i ) all ( vec_new [i] )
    : ~ i k 1
    ~ < k ( vec_len [i] way ) {
        : i a ( vec_at [i] way - k 1 )
        : i b2 ( vec_at [i] way k )
        : ~ i s 0
        ~ < s fine {
            : i x + + * % a gw fine / fine 2 * s - % b2 gw % a gw
            : i y + + * / a gw fine / fine 2 * s - / b2 gw / a gw
            ( vec_push [i] all + * y w x )
            = s + s 1
        }
        = k + k 1
    }
    ^ all
}

// Which pieces are one contour by their joins; and where none of its ends is left over, it is a ring.
@ __rings_told inout ( Vec MapLine ) lines ( Vec _End ) ends ( Vec MapJoin ) joins → v {
    : i n ( vec_len [MapLine] lines )
    : ~ ( Vec i ) up ( vec_with_cap [i] n )
    : ~ ( Vec i ) loose ( vec_zeroed [i] n )
    ~ < ( vec_len [i] up ) n { ( vec_push [i] up ( vec_len [i] up ) ) }
    ~ e ends { ( vec_put [i] loose . e line + 1 ( vec_at [i] loose . e line ) ) }
    ~ j joins {
        ( vec_put [i] loose . j a - ( vec_at [i] loose . j a ) 1 )
        ( vec_put [i] loose . j b - ( vec_at [i] loose . j b ) 1 )
        : i a ( __root up . j a )
        : i b2 ( __root up . j b )
        ? != a b2 { ( vec_put [i] up ? < a b2 b2 a ? < a b2 a b2 ) } {}
    }
    : ~ ( Vec i ) left ( vec_zeroed [i] n )
    : ~ i k 0
    ~ < k n { : i r ( __root up k ) ( vec_put [i] left r + ( vec_at [i] left r ) ( vec_at [i] loose k ) ) = k + k 1 }
    = k 0
    ~ < k n {
        : MapLine l ( vec_at [MapLine] lines k )
        : i r ( __root up k )
        ( vec_put [MapLine] lines k @ MapLine { . l long . l wide == ( vec_at [i] left r ) 0 r } )
        = k + k 1
    }
}

@ __root inout ( Vec i ) up i k → i {
    : ~ i r k
    ~ != r ( vec_at [i] up r ) { ( vec_put [i] up r ( vec_at [i] up ( vec_at [i] up r ) ) ) = r ( vec_at [i] up r ) }
    ^ r
}

// So many ends are looked at to find which belong together: a sheet has some thousand, and what has more is no map.
: i ENDS_MOST 24000

// The contours of a map.
@ contours_of MapInks o Cliffs cliffs → MapContours {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( _crests o )
    ( __cleaned on w h . o fine )
    ( _trimmed on w h )
    : ( Vec u ) whole ( mem_dup on )
    : ~ ( Vec i32 ) of ( vec_with_cap [i32] * w h )
    : ~ i k 0
    ~ < k * w h { ( vec_push [i32] of # i32 ? > # i ( vec_at [u] . cliffs on k ) 0 -3 ? > # i ( vec_at [u] on k ) 0 -2 -1 ) ? > # i ( vec_at [u] . cliffs on k ) 0 { ( vec_put [u] on k # u 0 ) } {} = k + k 1 }
    ( _unknotted on w h )
    : ~ ( Vec MapLine ) lines ( vec_new [MapLine] )
    : ~ ( Vec _End ) ends ( vec_new [_End] )
    : ~ i turn 0
    ~ < turn 2 {
        = k w
        ~ < k * w - h 1 {
            ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 | == turn 1 <= ( _many ( _ring on w k ) ) 1 {
                : ( Vec i ) places ( _piece_from on w k )
                : i n ( vec_len [i] places )
                ? >= n * 5 . o fine {
                    : i id ( vec_len [MapLine] lines )
                    : ~ f wide 0.0
                    : ~ i told 0
                    : ~ i j 0
                    ~ < j n { ( vec_put [i32] of ( vec_at [i] places j ) # i32 id ) ? == % j 3 0 { = wide + wide ( __ink_wide o whole ( vec_at [i] places j ) ) = told + told 1 } {} = j + j 1 }
                    : i a ( vec_at [i] places 0 )
                    : i b2 ( vec_at [i] places - n 1 )
                    : i dx - % a w % b2 w
                    : i dy - / a w / b2 w
                    : b ring & <= + * dx dx * dy dy 9 > n * 9 . o fine
                    ( vec_push [MapLine] lines @ MapLine { ( __more 1 / n . o fine ) / wide # f ( __more 1 told ) ring id } )
                    ? ring {} { ( vec_push [_End] ends ( __end_of places w F id ) ) ( vec_push [_End] ends ( __end_of places w T id ) ) }
                } {}
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
    : ~ ( Vec MapJoin ) joins ( vec_new [MapJoin] )
    ? <= ( vec_len [_End] ends ) ENDS_MOST {
        : i fine . o fine
        : i gw / w fine
        : i gh / h fine
        : ( Vec f32 ) tolls ( __toll o )
        : ~ _Ground g @ _Ground { gw gh ( vec_with_cap [f32] * gw gh ) ( vec_zeroed [i32] * gw gh ) }
        = k 0
        ~ < k * gw gh { : i q + * + * / k gw fine / fine 2 w + * % k gw fine / fine 2 ( vec_push [f32] . g toll ( vec_at [f32] tolls q ) ) = k + k 1 }
        = k 0
        ~ < k * w h { ? > # i ( vec_at [u] whole k ) 0 { ( vec_put [i32] . g whose + * / / k w fine gw / % k w fine # i32 -1 ) } {} = k + k 1 }
        : ~ ( Vec u ) inside ( vec_zeroed [u] ( vec_len [_End] ends ) )
        = k 0
        ~ < k ( vec_len [_End] ends ) {
            : _End e ( vec_at [_End] ends k )
            // (one that is at the edge of the sheet goes over it)
            ? | | < . e x 5 < . e y 5 | > . e x - w 6 > . e y - h 6 {} { ( vec_put [i32] . g whose + * / . e y fine gw / . e x fine # i32 + k 1 ) ( vec_put [u] inside k # u 1 ) }
            = k + k 1
        }
        : ~ ( Vec MapJoin ) all ( vec_new [MapJoin] )
        : ~ _Field field @ _Field { ( vec_zeroed [i32] * gw gh ) ( vec_zeroed [f32] * gw gh ) ( vec_zeroed [i32] * gw gh ) }
        = k 0
        ~ < k ( vec_len [_End] ends ) {
            ? == # i ( vec_at [u] inside k ) 1 { ( __reaches g ends k 34.0 fine field all ) } {}
            = k + k 1
        }
        // each end once, and the cheapest first
        ( sort_by [MapJoin] all \ MapJoin p MapJoin q → i { ^ ? < . p cost . q cost -1 ? > . p cost . q cost 1 0 } )
        : ~ ( Vec u ) used ( vec_zeroed [u] + 1 ( vec_len [_End] ends ) )
        ~ j all {
            ? & == # i ( vec_at [u] used . j a ) 0 == # i ( vec_at [u] used . j b ) 0 {
                ( vec_put [u] used . j a # u 1 )
                ( vec_put [u] used . j b # u 1 )
                : i la . ( vec_at [_End] ends . j a ) line
                : i lb . ( vec_at [_End] ends . j b ) line
                ( vec_push [MapJoin] joins @ MapJoin { la lb . j cost ( __dots_between . j way gw fine w ) } )
            } {}
        }
    } {}
    ( __rings_told lines ends joins )
    ^ @ MapContours { w h of lines joins }
}
