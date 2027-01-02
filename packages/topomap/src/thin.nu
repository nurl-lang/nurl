// topomap/thin.nu — lines one place wide out of ink, and how their places hang together.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `ink.nu`

// Eight places round one, in turn; the even ones share a side with it.
@ _dx i k → i { ^ ?? & k 7 { 0 → 1 1 → 1 2 → 0 3 → -1 4 → -1 5 → -1 6 → 0 _ → 1 } }

@ _dy i k → i { ^ ?? & k 7 { 0 → 0 1 → 1 2 → 1 3 → 1 4 → 0 5 → -1 6 → -1 _ → -1 } }

@ _in i w i h i x i y → b { ^ & & >= x 0 >= y 0 & < x w < y h }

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
    ^ ( _thin on w h )
}

@ _thin ( Vec u ) thick i w i h → ( Vec u ) {
    : ~ ( Vec u ) on ( mem_dup thick )
    : ~ i k 0
    : ~ b more T
    : ~ i turn 0
    ~ & more < turn 48 {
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

// Off go hairs: what is shorter than `least` places from its end to where three lines meet.
@ _shaved inout ( Vec u ) on i w i h i least → v {
    : ~ i k w
    ~ < k * w - h 1 {
        ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 == ( _turns ( _ring on w k ) ) 1 {
            : ~ ( Vec i ) way ( vec_new [i] )
            : ~ i at k
            : ~ i from -1
            : ~ b going T
            : ~ b hair F
            ~ going {
                ( vec_push [i] way at )
                ? >= ( _turns ( _ring on w at ) ) 3 { = hair T = going F } {
                    : ~ i next -1
                    : ~ i d 0
                    // (sides before corners, or a step goes round one)
                    ~ < d 8 {
                        : i e % + * 2 d / d 4 8
                        : i n + + at * w ( _dy e ) ( _dx e )
                        ? & & & < next 0 > # i ( vec_at [u] on n ) 0 != n from ! ( _has way n ) { = next n } {}
                        = d + d 1
                    }
                    ? | < next 0 >= ( vec_len [i] way ) least { = going F } { = from at = at next }
                }
            }
            ? hair { : ~ i j 0 ~ < j - ( vec_len [i] way ) 1 { ( vec_put [u] on ( vec_at [i] way j ) # u 0 ) = j + j 1 } } {}
        } {}
        = k + k 1
    }
}

@ _has ( Vec i ) v i x → b { ~ y v { ? == y x { ^ T } {} } ^ F }
