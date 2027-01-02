// topomap/cliffs.nu — which way cliffs fall: the short teeth on their black line stand on the lower side.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `contours.nu`

// A tooth: where it stands on the line, and which way it points.
: Tooth { f x f y f dx f dy }

// The teeth on a map's black lines: short hairs on a thin line that have others like them a few places on.
@ cliff_teeth MapInks o → ( Vec Tooth ) {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( _thinned o INK_BLACK 0.42 )
    ( _trimmed on w h )
    : ~ ( Vec Tooth ) all ( vec_new [Tooth] )
    : ~ i k w
    ~ < k * w - h 1 {
        ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 == ( _turns ( _ring on w k ) ) 1 {
            // back along the hair to the line it stands on
            : ~ i from -1
            : ~ i at k
            : ~ i long 0
            : ~ b going T
            : ~ b stands F
            ~ going {
                ? >= ( _turns ( _ring on w at ) ) 3 { = stands T = going F } {
                    : ~ i next -1
                    : ~ i d 0
                    ~ < d 8 {
                        : i e % + * 2 d / d 4 8
                        : i n + + at * w ( _dy e ) ( _dx e )
                        ? & & < next 0 > # i ( vec_at [u] on n ) 0 != n from { = next n } {}
                        = d + d 1
                    }
                    ? | < next 0 > long 6 { = going F } { = from at = at next = long + long 1 }
                }
            }
            ? & stands > long 1 {
                : f dx # f - % k w % at w
                : f dy # f - / k w / at w
                : f far ( f_max 1.0e-9 ( float_sqrt + * dx dx * dy dy ) )
                ( vec_push [Tooth] all @ Tooth { # f % at w # f / at w / dx far / dy far } )
            } {}
        } {}
        = k + k 1
    }
    : ~ ( Vec Tooth ) sure ( vec_new [Tooth] )
    ~ a all {
        : ~ i mates 0
        ~ b2 all {
            : f dx - . b2 x . a x
            : f dy - . b2 y . a y
            : f far ( float_sqrt + * dx dx * dy dy )
            // (beside each other along the line, not one behind the other)
            ? & & & > far 3.0 < far 22.0 > + * . a dx . b2 dx * . a dy . b2 dy 0.72 < ( float_abs + * dx . a dx * dy . a dy ) * 0.6 far { = mates + mates 1 } {}
        }
        ? >= mates 2 { ( vec_push [Tooth] sure a ) } {}
    }
    ^ sure
}
