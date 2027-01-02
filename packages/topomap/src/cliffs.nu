// topomap/cliffs.nu — cliffs, and which way they fall: short teeth stand on their black line, on the lower side.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/image/src/image.nu`
$ `deps/vmath/src/vmath.nu`
$ `ink.nu`
$ `thin.nu`

// The places that the line of a cliff runs over, 1, and which way it falls there; `teeth`: how many were seen.
: Cliffs { i w i h ( Vec u ) on ( Vec f32 ) dx ( Vec f32 ) dy i teeth }

@ __no_cliffs i w i h → Cliffs { ^ @ Cliffs { w h ( vec_zeroed [u] * w h ) ( vec_zeroed [f32] * w h ) ( vec_zeroed [f32] * w h ) 0 } }

// How black each dot is, 0 … 1, whatever lies under the black: a tooth over a contour is darker than that, and blue and red
// ink have one bright channel.
@ __blackness Image im → ( Vec f32 ) {
    : i n * . im width . im height
    : i ch . im channels
    // (of grey with a second channel for how clear it is only the first is a colour)
    : i colours ? < ch 3 1 3
    : ( Slice u ) px ( slice_from_vec [u] . im data )
    : ~ ( Vec f32 ) v ( vec_with_cap [f32] n )
    : ~ i k 0
    ~ < k n {
        : ~ i most 0
        : ~ i c 0
        ~ < c colours { : i x # i ( slice_at [u] px + * k ch c ) ? > x most { = most x } {} = c + c 1 }
        ( vec_push [f32] v # f32 ( f_clamp / # f - 181 most 181.0 0.0 1.0 ) )
        = k + k 1
    }
    ^ v
}

@ __black_at ( Slice f32 ) v i w i h f x f y → f {
    ? | | < x 0.0 < y 0.0 | >= x # f - w 1 >= y # f - h 1 { ^ 0.0 } {}
    : i x0 # i x
    : i y0 # i y
    : f a - x # f x0
    : i q + * y0 w x0
    ^ ( f_lerp ( f_lerp # f ( slice_at [f32] v q ) # f ( slice_at [f32] v + q 1 ) a ) ( f_lerp # f ( slice_at [f32] v + q w ) # f ( slice_at [f32] v + + q w 1 ) a ) - y # f y0 )
}

// A piece of line from where it ends or meets others to the next such place, taken off `on`.
@ _piece_from inout ( Vec u ) on i w i from → ( Vec i ) {
    : ~ ( Vec i ) all ( vec_new [i] )
    : ~ i at from
    : ~ b going T
    ~ going {
        ( vec_push [i] all at )
        ( vec_put [u] on at # u 0 )
        : ~ i next -1
        : ~ i d 0
        // (sides before corners)
        ~ < d 8 { : i e % + * 2 d / d 4 8 : i n + + at * w ( _dy e ) ( _dx e ) ? & < next 0 > # i ( vec_at [u] on n ) 0 { = next n } {} = d + d 1 }
        ? | < next 0 | == % next w 0 == % next w - w 1 { = going F } { = at next }
    }
    ^ all
}

// Where lines meet they are cut, so that each piece has two ends.
@ _unknotted inout ( Vec u ) on i w i h → v {
    : ~ ( Vec i ) knots ( vec_new [i] )
    : ~ i k w
    ~ < k * w - h 1 { ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 >= ( _turns ( _ring on w k ) ) 3 { ( vec_push [i] knots k ) } {} = k + k 1 }
    ~ q knots { ( vec_put [u] on q # u 0 ) }
}

// A line of places as an even one (flat: z is 0): each point the middle of the seven round it.
@ __evened ( Vec i ) line i w → ( Vec V3 ) {
    : ~ ( Vec V3 ) all ( vec_new [V3] )
    : i n ( vec_len [i] line )
    : ~ i k 0
    ~ < k n {
        // (towards its ends of fewer, as many on both sides)
        : ~ i r 3
        ? < k r { = r k } {}
        ? < - - n 1 k r { = r - - n 1 k } {}
        : ~ i x 0
        : ~ i y 0
        : ~ i j - k r
        ~ <= j + k r { = x + x % ( vec_at [i] line j ) w = y + y / ( vec_at [i] line j ) w = j + j 1 }
        ( vec_push [V3] all ( v3 / # f x # f + 1 * 2 r / # f y # f + 1 * 2 r 0.0 ) )
        = k + k 1
    }
    ^ all
}

@ __point_near ( Vec V3 ) line i k → V3 { : i n ( vec_len [V3] line ) ^ ( vec_at [V3] line ? < k 0 0 ? >= k n - n 1 k ) }

// Which way a line goes at a point.
@ __goes ( Vec V3 ) line i k → V3 { ^ ( v3_unit_or ( v3_sub ( __point_near line + k 4 ) ( __point_near line - k 4 ) ) ( v3 1.0 0.0 0.0 ) ) }

// Does it turn a corner there?
@ __corner_at ( Vec V3 ) line i k → b {
    : V3 here ( __point_near line k )
    : V3 a ( v3_unit_or ( v3_sub here ( __point_near line - k 6 ) ) ( v3_zero ) )
    : V3 b2 ( v3_unit_or ( v3_sub ( __point_near line + k 6 ) here ) ( v3_zero ) )
    ^ & & > k 2 < k - ( vec_len [V3] line ) 3 < ( v3_dot a b2 ) 0.6
}

// The teeth on one side of a line, as places along it: dark specks beside it that are short both ways.
@ __teeth_beside ( Slice f32 ) v i w i h ( Vec V3 ) line f side → ( Vec i ) {
    : ~ ( Vec i ) all ( vec_new [i] )
    : i n ( vec_len [V3] line )
    : ~ i from -1
    : ~ i long 0
    : ~ i k 0
    ~ <= k n {
        : ~ b dark F
        : ~ b beyond F
        ? < k n {
            : V3 q ( vec_at [V3] line k )
            : V3 t ( __goes line k )
            : f nx * side - 0.0 . t y
            : f ny * side . t x
            // (the line itself reaches some two dots to each side, and its teeth four and a half)
            : f near * 0.5 + ( __black_at v w h + . q x * 3.1 nx + . q y * 3.1 ny ) ( __black_at v w h + . q x * 3.7 nx + . q y * 3.7 ny )
            = dark > near 0.25
            = beyond > ( __black_at v w h + . q x * 6.5 nx + . q y * 6.5 ny ) 0.30
        } {}
        ? dark { ? < from 0 { = from k = long 0 } {} ? beyond { = long + long 1 } {} } {
            ? >= from 0 {
                // (a speck, not a line that runs along or one that goes off)
                ? & < ( v3_len ( v3_sub ( vec_at [V3] line - k 1 ) ( vec_at [V3] line from ) ) ) 3.5 == long 0 { ( vec_push [i] all / + from - k 1 2 ) } {}
                = from -1
            } {}
        }
        = k + k 1
    }
    ^ all
}

// The cliffs of a map, in its dots.
@ cliffs_seen Image im MapInks o → Cliffs {
    : i w . o w
    : i h . o h
    : ~ Cliffs c ( __no_cliffs w h )
    : ( Vec f32 ) black ( __blackness im )
    : ( Slice f32 ) v ( slice_from_vec [f32] black )
    // the black lines without the teeth
    : ~ ( Vec u ) on ( _thinned o INK_BLACK 0.42 )
    ( _trimmed on w h )
    // (the shortest hairs first: a tooth is shorter than what is left of the line beyond it)
    : ~ i least 3
    ~ <= least 8 { ( _shaved on w h least ) = least + least 1 }
    ( _trimmed on w h )
    ( _unknotted on w h )
    : ~ i turn 0
    ~ < turn 2 {
        : ~ i k w
        ~ < k * w - h 1 {
            ? & & > # i ( vec_at [u] on k ) 0 & > % k w 0 < % k w - w 1 | == turn 1 <= ( _many ( _ring on w k ) ) 1 {
                : ( Vec i ) places ( _piece_from on w k )
                ? >= ( vec_len [i] places ) 11 {
                    : ( Vec V3 ) line ( __evened places w )
                    : ( Vec i ) left ( __teeth_beside v w h line 1.0 )
                    : ( Vec i ) right ( __teeth_beside v w h line -1.0 )
                    ( __fallen c places line left right 1.0 )
                    ( __fallen c places line right left -1.0 )
                } {}
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
    ^ c
}

// Teeth that follow one another along a line, with hardly any on its other side, make that stretch of it a cliff.
@ __fallen inout Cliffs c ( Vec i ) places ( Vec V3 ) line ( Vec i ) teeth ( Vec i ) others f side → v {
    : i n ( vec_len [V3] line )
    : i many ( vec_len [i] teeth )
    : ~ i from 0
    ~ < from many {
        : ~ i to from
        ~ & < + to 1 many ( __follow line ( vec_at [i] teeth to ) ( vec_at [i] teeth + to 1 ) ) { = to + to 1 }
        : i k0 ( vec_at [i] teeth from )
        : i k1 ( vec_at [i] teeth to )
        : ~ i against 0
        ~ q others { ? & >= q - k0 3 <= q + k1 3 { = against + against 1 } {} }
        : i here + 1 - to from
        ? & >= here 2 <= * 3 against here {
            = . c teeth + . c teeth here
            // (the line goes on a little beyond its last tooth: seven dots are not more than sixteen places)
            : V3 first ( vec_at [V3] line k0 )
            : V3 last ( vec_at [V3] line k1 )
            : ~ i k ? < k0 16 0 - k0 16
            ~ & < k n <= k + k1 16 {
                : V3 p ( vec_at [V3] line k )
                ? & | >= k k0 < ( v3_len ( v3_sub p first ) ) 7.0 | <= k k1 < ( v3_len ( v3_sub p last ) ) 7.0 {
                    : i q ( vec_at [i] places k )
                    : V3 t ( __goes line k )
                    ( vec_put [u] . c on q # u 1 )
                    ( vec_put [f32] . c dx q # f32 * side - 0.0 . t y )
                    ( vec_put [f32] . c dy q # f32 * side . t x )
                } {}
                = k + k 1
            }
        } {}
        = from + to 1
    }
}

// Are two teeth one after the other on the same cliff: neither too near nor too far, and no corner between them?
@ __follow ( Vec V3 ) line i a i b2 → b {
    : f far ( v3_len ( v3_sub ( vec_at [V3] line b2 ) ( vec_at [V3] line a ) ) )
    ? | < far 3.0 > far 14.0 { ^ F } {}
    : ~ i k a
    ~ <= k b2 { ? ( __corner_at line k ) { ^ F } {} = k + k 1 }
    ^ T
}

// The same cliffs on a sheet with `fine` times as many places a side: each place is joined to those beside it.
@ cliffs_finer Cliffs c i fine → Cliffs {
    : i w * fine . c w
    : ~ Cliffs out ( __no_cliffs w * fine . c h )
    = . out teeth . c teeth
    : ~ i k . c w
    ~ < k * . c w - . c h 1 {
        ? & & > # i ( vec_at [u] . c on k ) 0 > % k . c w 0 < % k . c w - . c w 1 {
            : i x + / fine 2 * fine % k . c w
            : i y + / fine 2 * fine / k . c w
            : ~ i d 0
            ~ < d 8 {
                : b there > # i ( vec_at [u] . c on + + k * . c w ( _dy d ) ( _dx d ) ) 0
                : ~ i s 0
                ~ < s ? there fine 1 {
                    : i q + * + y * s ( _dy d ) w + x * s ( _dx d )
                    ( vec_put [u] . out on q # u 1 )
                    ( vec_put [f32] . out dx q ( vec_at [f32] . c dx k ) )
                    ( vec_put [f32] . out dy q ( vec_at [f32] . c dy k ) )
                    = s + s 1
                }
                = d + d 1
            }
        } {}
        = k + k 1
    }
    ^ out
}
