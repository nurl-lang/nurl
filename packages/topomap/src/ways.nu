// topomap/ways.nu — the roads on a map, and how far its places are apart.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `contours.nu`

// A road or a track: its middle, in the picture's places. `main`: drawn in red.
: MapWay { ( Vec V2 ) line b main }

// The lines of one ink that are longer than `least` places, as points some five places apart.
@ __long_lines MapInks o i ink i least b main inout ( Vec MapWay ) out → v {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( _thinned o ink 0.5 )
    ( _trimmed on w h )
    // (where lines meet they are cut, so that each piece has two ends)
    : ~ ( Vec i ) knots ( vec_new [i] )
    : ~ i k w
    ~ < k * w - h 1 { ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 >= ( _turns ( _ring on w k ) ) 3 { ( vec_push [i] knots k ) } {} = k + k 1 }
    ~ q knots { ( vec_put [u] on q # u 0 ) }
    : ~ i turn 0
    ~ < turn 2 {
        = k w
        ~ < k * w - h 1 {
            ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 | == turn 1 <= ( _many ( _ring on w k ) ) 1 {
                : ~ ( Vec i ) all ( vec_new [i] )
                : ~ i at k
                : ~ b going T
                ~ going {
                    ( vec_push [i] all at )
                    ( vec_put [u] on at # u 0 )
                    : ~ i next -1
                    : ~ i d 0
                    ~ < d 8 { : i e % + * 2 d / d 4 8 : i n + + at * w ( _dy e ) ( _dx e ) ? & < next 0 > # i ( vec_at [u] on n ) 0 { = next n } {} = d + d 1 }
                    ? | < next 0 | == % next w 0 == % next w - w 1 { = going F } { = at next }
                }
                : i n ( vec_len [i] all )
                ? >= n least {
                    : ~ ( Vec V2 ) line ( vec_new [V2] )
                    : ~ i j 0
                    ~ < j n { ( vec_push [V2] line ( v2 # f % ( vec_at [i] all j ) w # f / ( vec_at [i] all j ) w ) ) = j + j 5 }
                    ( vec_push [V2] line ( v2 # f % ( vec_at [i] all - n 1 ) w # f / ( vec_at [i] all - n 1 ) w ) )
                    ( vec_push [MapWay] out @ MapWay { line main } )
                } {}
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
}

// The roads and tracks. What is black and has short teeth all along it is a cliff, and letters are short.
@ ways_of MapInks o → ( Vec MapWay ) {
    : ~ ( Vec MapWay ) all ( vec_new [MapWay] )
    ( __long_lines o INK_RED 26 T all )
    ( __long_lines o INK_BLACK 46 F all )
    ^ all
}

// Maps have a few dozen crosses; what has more is ruled paper, or worse.
: i CROSSES_MOST 2000

// How many places a kilometre is, by the crosses that maps have at every one; 0 where there are none.
@ places_a_kilometre MapInks o → f {
    : i w . o w
    : i h . o h
    : ~ ( Vec i ) at ( vec_new [i] )
    : ~ i y 16
    ~ < y - h 16 {
        : ~ i x 16
        ~ < x - w 16 {
            ? ( __dark o + * y w x ) {
                : ~ i arms 0
                : ~ i d 0
                ~ < d 8 {
                    : ~ i r 1
                    ~ & <= r 11 ( __dark o + * + y * r ( _dy d ) w + x * r ( _dx d ) ) { = r + r 1 }
                    ? > r 11 { = arms + arms 1 } {}
                    // (nothing between the arms)
                    = d + d 2
                }
                : b clear & & ! ( __dark o + * - y 5 w - x 5 ) ! ( __dark o + * - y 5 w + x 5 ) & ! ( __dark o + * + y 5 w - x 5 ) ! ( __dark o + * + y 5 w + x 5 )
                ? & == arms 4 clear { ( vec_push [i] at + * y w x ) ? > ( vec_len [i] at ) CROSSES_MOST { ^ 0.0 } {} } {}
            } {}
            = x + x 1
        }
        = y + y 1
    }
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
