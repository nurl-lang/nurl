// topomap/ways.nu — the roads on a map, and how far its places are apart.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `ink.nu`
$ `thin.nu`
$ `cliffs.nu`

// A road or a track: its middle, in the picture's dots. `main`: drawn in red. Where two meet both have the very same point.
: MapWay { ( Vec V2 ) line b main }

// A piece of a line of one ink; `kept`: whether it is a way; `before` and `after`: a place it goes on to beyond its ends, to
// meet another, or -1.
: _Stretch { ( Vec i ) places b main b kept i before i after }

// `whose`: by places, the ways that are known already.
// The lines of one ink, cut where they meet. Those that are longer than `least` places are ways, the others may be parts of
// one, or letters.
@ __stretches MapInks o Cliffs c i ink i least b main ( Vec i32 ) whose inout ( Vec _Stretch ) out → v {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( _thinned o ink 0.5 )
    ( _trimmed on w h )
    // (what is a cliff is no way)
    : ~ i k 0
    ~ < k * w h { ? > # i ( vec_at [u] . c on k ) 0 { ( vec_put [u] on k # u 0 ) } {} = k + k 1 }
    // (a road drawn in red has a black line along either side, which is no way of its own)
    = k 0
    ~ < k * w h { ? & > # i ( vec_at [u] on k ) 0 >= ( __other_near whose w h k 0 4 ) 0 { ( vec_put [u] on k # u 0 ) } {} = k + k 1 }
    // (nor is a cross that marks a kilometre, and the way that it is printed over goes on beyond it)
    ? == ink INK_BLACK {
        : ( Vec i ) crosses ( _crosses o )
        ~ q crosses {
            : ~ i e -17
            ~ <= e 17 {
                : ~ i f2 -1
                ~ <= f2 1 {
                    : i x % q w
                    : i y / q w
                    ? ( _in w h + x e + y f2 ) { ( vec_put [u] on + * + y f2 w + x e # u 0 ) } {}
                    ? ( _in w h + x f2 + y e ) { ( vec_put [u] on + * + y e w + x f2 # u 0 ) } {}
                    = f2 + f2 1
                }
                = e + e 1
            }
        }
        ( _trimmed on w h )
    } {}
    ( _unknotted on w h )
    : ~ i turn 0
    ~ < turn 2 {
        = k w
        ~ < k * w - h 1 {
            ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 | == turn 1 <= ( _many ( _ring on w k ) ) 1 {
                : ( Vec i ) places ( _piece_from on w k )
                : i n ( vec_len [i] places )
                ? >= n 3 { ( vec_push [_Stretch] out @ _Stretch { places main >= n least -1 -1 } ) } {}
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
}

// How far the end of a way looks for another that it meets, and for its own other half beyond a gap, in dots.
: i MEETS 6

: i GAP 14

// …and where both halves look straight at each other: a way aslant under a kilometre's cross loses so much.
: i GAP_STRAIGHT 26

// The nearest place of another way round a place, no more than `r` away, or -1. `whose`: by places, the number of the way
// there and one.
@ __other_near ( Vec i32 ) whose i w i h i q i own i r → i {
    : i x % q w
    : i y / q w
    : ~ i best -1
    : ~ i near + 1 * r r
    : ~ i j - 0 r
    ~ <= j r {
        : ~ i i0 - 0 r
        ~ <= i0 r {
            ? ( _in w h + x i0 + y j ) {
                : i e + * + y j w + x i0
                : i it # i ( vec_at [i32] whose e )
                : i d + * i0 i0 * j j
                ? & & > it 0 != it own < d near { = near d = best e } {}
            } {}
            = i0 + i0 1
        }
        = j + j 1
    }
    ^ best
}

@ __drawn_in inout ( Vec i32 ) whose ( Vec i ) places i number → v { ~ q places { ( vec_put [i32] whose q # i32 number ) } }

// Which way a stretch looks at its first place, or at its last.
@ __looks ( Vec i ) places i w b last → V2 {
    : i n ( vec_len [i] places )
    : i far ? < n 9 - n 1 8
    : i a ( vec_at [i] places ? last - n 1 0 )
    : i b2 ( vec_at [i] places ? last - - n 1 far far )
    : f dx # f - % a w % b2 w
    : f dy # f - / a w / b2 w
    : f long ( f_max 1.0e-9 ( float_sqrt + * dx dx * dy dy ) )
    ^ ( v2 / dx long / dy long )
}

// An end of a way that meets nothing.
: _Loose { i at i place V2 looks b last }

// The roads and tracks. What is black and has short teeth along it is a cliff, and letters are short; but what is short and
// leads from one way to another is a part of them.
@ ways_of MapInks o Cliffs c → ( Vec MapWay ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec _Stretch ) all ( vec_new [_Stretch] )
    : ~ ( Vec i32 ) whose ( vec_zeroed [i32] * w h )
    ( __stretches o c INK_RED 26 T whose all )
    : ~ i r0 0
    ~ < r0 ( vec_len [_Stretch] all ) { ? . ( vec_at [_Stretch] all r0 ) kept { ( __drawn_in whose . ( vec_at [_Stretch] all r0 ) places + r0 1 ) } {} = r0 + r0 1 }
    ( __stretches o c INK_BLACK 46 F whose all )
    : i n ( vec_len [_Stretch] all )
    : ~ i k 0
    ~ < k n { : _Stretch s2 ( vec_at [_Stretch] all k ) ? & . s2 kept ! . s2 main { ( __drawn_in whose . s2 places + k 1 ) } {} = k + k 1 }
    : ~ i turn 0
    ~ < turn 3 {
        = k 0
        ~ < k n {
            : _Stretch s2 ( vec_at [_Stretch] all k )
            ? ! . s2 kept {
                : i a ( __other_near whose w h ( vec_at [i] . s2 places 0 ) + k 1 MEETS )
                : i b2 ( __other_near whose w h ( vec_at [i] . s2 places - ( vec_len [i] . s2 places ) 1 ) + k 1 MEETS )
                ? & & >= a 0 >= b2 0 | != a b2 > ( vec_len [i] . s2 places ) * 3 MEETS { ( __drawn_in whose . s2 places + k 1 ) ( vec_put [_Stretch] all k @ _Stretch { ( mem_dup . s2 places ) . s2 main T -1 -1 } ) } {}
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
    // where an end comes near another way it goes on to it, and both have a point there
    : ~ ( Vec u ) joint ( vec_zeroed [u] * w h )
    : ~ ( Vec _Loose ) loose ( vec_new [_Loose] )
    = k 0
    ~ < k n {
        : _Stretch s2 ( vec_at [_Stretch] all k )
        ? . s2 kept {
            : i first ( vec_at [i] . s2 places 0 )
            : i last ( vec_at [i] . s2 places - ( vec_len [i] . s2 places ) 1 )
            : i a ( __other_near whose w h first + k 1 MEETS )
            : i b2 ( __other_near whose w h last + k 1 MEETS )
            ? >= a 0 { ( vec_put [u] joint a # u 1 ) } { ( vec_push [_Loose] loose @ _Loose { k first ( __looks . s2 places w F ) F } ) }
            ? >= b2 0 { ( vec_put [u] joint b2 # u 1 ) } { ( vec_push [_Loose] loose @ _Loose { k last ( __looks . s2 places w T ) T } ) }
            ( vec_put [_Stretch] all k @ _Stretch { ( mem_dup . s2 places ) . s2 main T a b2 } )
        } {}
        = k + k 1
    }
    // names and other ways are printed over some: two ends that look at each other over a gap are one way
    : i free ( vec_len [_Loose] loose )
    : ~ ( Vec u ) used ( vec_zeroed [u] + free 1 )
    = k 0
    ~ & < k free < free 3000 {
        : _Loose a ( vec_at [_Loose] loose k )
        : ~ i best -1
        : ~ f least 1.0e9
        : ~ i j + k 1
        ~ & < j free == # i ( vec_at [u] used k ) 0 {
            : _Loose b2 ( vec_at [_Loose] loose j )
            : f dx # f - % . b2 place w % . a place w
            : f dy # f - / . b2 place w / . a place w
            : f far ( f_max 1.0e-9 ( float_sqrt + * dx dx * dy dy ) )
            ? & & < far # f GAP_STRAIGHT == # i ( vec_at [u] used j ) 0 & != . a at . b2 at == . ( vec_at [_Stretch] all . a at ) main . ( vec_at [_Stretch] all . b2 at ) main {
                : f ahead / + * dx . . a looks x * dy . . a looks y far
                : f back / - 0.0 + * dx . . b2 looks x * dy . . b2 looks y far
                ? & & > ahead ? < far # f GAP 0.8 0.95 > back ? < far # f GAP 0.8 0.95 < far least { = least far = best j } {}
            } {}
            = j + j 1
        }
        ? >= best 0 {
            : _Loose b2 ( vec_at [_Loose] loose best )
            ( vec_put [u] used k # u 1 )
            ( vec_put [u] used best # u 1 )
            : _Stretch s2 ( vec_at [_Stretch] all . a at )
            ( vec_put [_Stretch] all . a at @ _Stretch { ( mem_dup . s2 places ) . s2 main T ? . a last . s2 before . b2 place ? . a last . b2 place . s2 after } )
            ( vec_put [u] joint . b2 place # u 1 )
        } {}
        = k + k 1
    }
    : ~ ( Vec MapWay ) ways ( vec_new [MapWay] )
    ~ s2 all { ? . s2 kept { ( vec_push [MapWay] ways @ MapWay { ( __pointed s2 joint w ) . s2 main } ) } {} }
    ^ ways
}

// A stretch as points some five places apart, with those where others meet it among them.
@ __pointed _Stretch s2 ( Vec u ) joint i w → ( Vec V2 ) {
    : ~ ( Vec V2 ) line ( vec_new [V2] )
    : i n ( vec_len [i] . s2 places )
    ? >= . s2 before 0 { ( vec_push [V2] line ( v2 # f % . s2 before w # f / . s2 before w ) ) } {}
    : ~ i j 0
    ~ < j n {
        : i q ( vec_at [i] . s2 places j )
        ? | | == % j 5 0 == j - n 1 > # i ( vec_at [u] joint q ) 0 { ( vec_push [V2] line ( v2 # f % q w # f / q w ) ) } {}
        = j + j 1
    }
    ? >= . s2 after 0 { ( vec_push [V2] line ( v2 # f % . s2 after w # f / . s2 after w ) ) } {}
    ^ line
}

// Maps have a few dozen crosses; what has more is ruled paper, or worse.
: i CROSSES_MOST 2000

// The middles of the crosses that maps have at every kilometre; none where there are more than any map has.
@ _crosses MapInks o → ( Vec i ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec i ) at ( vec_new [i] )
    : ~ i y 20
    ~ < y - h 20 {
        : ~ i x 20
        ~ < x - w 20 {
            ? ( __dark o + * y w x ) {
                : ~ i arms 0
                // (they end, as those of two ways that cross do not; one may have a way along it)
                : ~ i ended 0
                : ~ i d 0
                ~ < d 8 {
                    : ~ i r 1
                    ~ & <= r 20 ( __dark o + * + y * r ( _dy d ) w + x * r ( _dx d ) ) { = r + r 1 }
                    ? > r 11 { = arms + arms 1 } {}
                    ? <= r 20 { = ended + ended 1 } {}
                    // (nothing between the arms)
                    = d + d 2
                }
                : b clear & & ! ( __dark o + * - y 5 w - x 5 ) ! ( __dark o + * - y 5 w + x 5 ) & ! ( __dark o + * + y 5 w - x 5 ) ! ( __dark o + * + y 5 w + x 5 )
                ? & & == arms 4 >= ended 3 clear { ( vec_push [i] at + * y w x ) ? > ( vec_len [i] at ) CROSSES_MOST { ^ ( vec_new [i] ) } {} } {}
            } {}
            = x + x 1
        }
        = y + y 1
    }
    ^ at
}

// How many places a kilometre is, by those crosses; 0 where there are none.
@ places_a_kilometre MapInks o → f {
    : i w . o w
    : ( Vec i ) at ( _crosses o )
    // the distance that most pairs in a row or a column have
    : ~ ( Vec i ) votes ( vec_zeroed [i] 4096 )
    ~ a at {
        ~ b2 at {
            : i dx - % b2 w % a w
            : i dy - / b2 w / a w
            : i far ? & <= dy 2 >= dy -2 dx ? & <= dx 2 >= dx -2 dy 0
            ? & > far 60 < far 4090 { : ~ i e -2 ~ <= e 2 { ( vec_put [i] votes + far e + ( vec_at [i] votes + far e ) ? == e 0 3 1 ) = e + e 1 } } {}
        }
    }
    : ~ i best 0
    : ~ i most 2
    : ~ i k 60
    ~ < k 4090 { ? > ( vec_at [i] votes k ) most { = most ( vec_at [i] votes k ) = best k } {} = k + k 1 }
    ^ # f best
}

@ __dark MapInks o i k → b { ^ & == # i ( vec_at [u] . o ink k ) INK_BLACK > # f ( vec_at [f32] . o much k ) 0.3 }
