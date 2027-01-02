// topomap/ink.nu — what each pixel of a map is: some ground, and some ink over it.
//
// A map is printed in few colours, and lines have soft edges, so a pixel is taken for a mixture of one ground and one
// ink, and the mixture that comes nearest to it is what it is.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/image/src/image.nu`
$ `deps/vmath/src/vmath.nu`

// Grounds.
: i GROUND_WOOD 0
: i GROUND_WATER 1
: i GROUND_MIRE 2
: i GROUND_DAMP 3
: i GROUND_BARE 4
: i GROUND_FIELD 5
: i GROUND_OPEN_MIRE 6
: i GROUND_GREEN 7
: i GROUND_SAND 8

: i GROUND_CLIFF 9

// Inks.
: i INK_NONE 0
: i INK_CONTOUR 1
: i INK_BLACK 2
: i INK_BLUE 3
: i INK_RED 4
: i INK_VIOLET 5
: i INK_HATCH 6

// w × h places; `much`: how much of the ink there is, 0 … 1; `fine`: how many of its places a dot of the picture is wide.
: MapInks { i w i h ( Vec u ) ground ( Vec u ) ink ( Vec f32 ) much i fine }

: _Mix { i ground i ink f much }

@ __ground_colour i k → V3 {
    ^ ?? k { 0 → ( v3 255.0 255.0 255.0 ) 1 → ( v3 84.0 255.0 255.0 ) 2 → ( v3 192.0 235.0 235.0 ) 3 → ( v3 227.0 245.0 245.0 ) 4 → ( v3 210.0 199.0 208.0 ) 5 → ( v3 255.0 215.0 138.0 ) 6 → ( v3 212.0 194.0 84.0 ) 7 → ( v3 231.0 252.0 143.0 ) _ → ( v3 250.0 246.0 214.0 ) }
}

@ __ink_colour i k → V3 {
    ^ ?? k { 1 → ( v3 181.0 86.0 23.0 ) 2 → ( v3 0.0 0.0 0.0 ) 3 → ( v3 0.0 158.0 249.0 ) 4 → ( v3 213.0 1.0 8.0 ) 5 → ( v3 190.0 50.0 255.0 ) 6 → ( v3 184.0 216.0 64.0 ) _ → ( v3 0.0 135.0 248.0 ) }
}

// What a colour is a mixture of.
@ __unmixed V3 c → _Mix {
    : ~ _Mix best @ _Mix { 0 0 0.0 }
    : ~ f least 1.0e9
    : ~ i g 0
    ~ < g 9 {
        : V3 under ( __ground_colour g )
        // (a ground that is rarer has to fit a little better)
        : f rare ? == g 0 0.0 40.0
        : f bare + rare ( __far2 c under )
        ? < bare least { = least bare = best @ _Mix { g INK_NONE 0.0 } } {}
        : ~ i k 1
        ~ <= k 7 {
            : V3 d ( v3_sub ( __ink_colour k ) under )
            : f t ( f_clamp / ( v3_dot ( v3_sub c under ) d ) ( v3_dot d d ) 0.0 1.0 )
            : f off + + rare 60.0 ( __far2 c ( v3_mad under d t ) )
            ? & > t 0.08 < off least { = least off = best @ _Mix { g ? == k 7 INK_BLUE k t } } {}
            = k + k 1
        }
        = g + g 1
    }
    ^ best
}

@ __far2 V3 a V3 b → f { : V3 d ( v3_sub a b ) ^ ( v3_dot d d ) }

// The grounds and inks of a picture.
@ inks_of Image im → MapInks {
    : i n * . im width . im height
    : ~ ( Vec u ) ground ( vec_with_cap [u] n )
    : ~ ( Vec u ) ink ( vec_with_cap [u] n )
    : ~ ( Vec f32 ) much ( vec_with_cap [f32] n )
    : ( Slice u ) px ( slice_from_vec [u] . im data )
    : i ch . im channels
    // (a map has some thousands of colours, and each is taken apart once)
    : ~ ( HashMap i i ) seen ( map_new [i i] )
    : ~ ( Vec _Mix ) mixes ( vec_new [_Mix] )
    : ~ i k 0
    ~ < k n {
        : i at * k ch
        : i r # i ( slice_at [u] px at )
        : i g ? < ch 3 r # i ( slice_at [u] px + at 1 )
        : i b2 ? < ch 3 r # i ( slice_at [u] px + at 2 )
        : i key + + * r 65536 * g 256 b2
        : i which ?? ( map_get [i i] seen key \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } ) {
            T w → w
            F → {
                : i w ( vec_len [_Mix] mixes )
                ( vec_push [_Mix] mixes ( __unmixed ( v3 # f r # f g # f b2 ) ) )
                : ?i _was ( map_set [i i] seen key w \ i x → i { ^ ( hash_int x ) } \ i x i y → b { ^ == x y } )
                w
            }
        }
        : _Mix m ( vec_at [_Mix] mixes which )
        ( vec_push [u] ground # u . m ground )
        ( vec_push [u] ink # u . m ink )
        ( vec_push [f32] much # f32 . m much )
        = k + k 1
    }
    : ~ MapInks o @ MapInks { . im width . im height ground ink much 1 }
    ( __grounds_under o )
    // (names are written over waters and mires, with a white rim round each letter)
    ( __closed o GROUND_WATER 5 )
    ( __closed o GROUND_MIRE 4 )
    ^ o
}

// Under much ink one cannot tell the ground: it is what lies most beside it.
@ __grounds_under inout MapInks o → v {
    : i w . o w
    : i h . o h
    : ~ i turn 0
    ~ < turn 2 {
        : ( Vec u ) was ( mem_dup . o ground )
        : ~ i y 0
        ~ < y h {
            : ~ i x 0
            ~ < x w {
                : i k + * y w x
                ? > # f ( vec_at [f32] . o much k ) 0.30 {
                    : ~ ( Vec i ) votes ( vec_zeroed [i] 9 )
                    : ~ i j -3
                    ~ <= j 3 {
                        : ~ i i0 -3
                        ~ <= i0 3 {
                            : i a + x i0
                            : i b2 + y j
                            ? & & >= a 0 >= b2 0 & < a w < b2 h {
                                : i q + * b2 w a
                                ? < # f ( vec_at [f32] . o much q ) 0.15 { : i g # i ( vec_at [u] was q ) ( vec_put [i] votes g + 1 ( vec_at [i] votes g ) ) } {}
                            } {}
                            = i0 + i0 1
                        }
                        = j + j 1
                    }
                    : ~ i best -1
                    : ~ i most 0
                    : ~ i g 0
                    ~ < g 9 { ? > ( vec_at [i] votes g ) most { = most ( vec_at [i] votes g ) = best g } {} = g + g 1 }
                    ? >= best 0 { ( vec_put [u] . o ground k # u best ) } {}
                } {}
                = x + x 1
            }
            = y + y 1
        }
        = turn + turn 1
    }
}

// Gaps in a ground that are narrower than 2 r places belong to it: as far as it reaches when it is grown by r and then
// shrunk by as much.
@ __closed inout MapInks o i ground i r → v {
    : i w . o w
    : i h . o h
    : ~ ( Vec u ) on ( vec_with_cap [u] * w h )
    ~ g . o ground { ( vec_push [u] on # u ? == # i g ground 1 0 ) }
    : ( Vec i32 ) grown ( __steps_to on w h 1 )
    : ~ i k 0
    ~ < k * w h { ( vec_put [u] on k # u ? <= # i ( vec_at [i32] grown k ) r 1 0 ) = k + k 1 }
    : ( Vec i32 ) left ( __steps_to on w h 0 )
    = k 0
    ~ < k * w h { ? > # i ( vec_at [i32] left k ) r { ( vec_put [u] . o ground k # u ground ) } {} = k + k 1 }
}

// How many steps, sides and corners alike, each place is from one that is `what`.
@ __steps_to ( Vec u ) on i w i h i what → ( Vec i32 ) {
    : ~ ( Vec i32 ) far ( vec_with_cap [i32] * w h )
    ~ x on { ( vec_push [i32] far # i32 ? == # i x what 0 100000 ) }
    : ( Slice i32 ) v ( slice_from_vec [i32] far )
    : ~ i turn 0
    ~ < turn 2 {
        : ~ i q 0
        ~ < q * w h {
            : i k ? == turn 0 q - - * w h 1 q
            : i x % k w
            : i y / k w
            : i s ? == turn 0 -1 1
            : ~ i best # i ( slice_at [i32] v k )
            : b side & >= + x s 0 < + x s w
            ? side { = best ( __fewer best + 1 # i ( slice_at [i32] v + k s ) ) } {}
            ? & >= + y s 0 < + y s h {
                = best ( __fewer best + 1 # i ( slice_at [i32] v + k * s w ) )
                ? side { = best ( __fewer best + 1 # i ( slice_at [i32] v + + k * s w s ) ) } {}
                ? & >= - x s 0 < - x s w { = best ( __fewer best + 1 # i ( slice_at [i32] v - + k * s w s ) ) } {}
            } {}
            ( slice_put [i32] v k # i32 best )
            = q + q 1
        }
        = turn + turn 1
    }
    ^ far
}

@ __fewer i a i b → i { ^ ? < a b a b }

// The same sheet with twice as many places a side. Where contours run two or three dots apart, what lies between them is
// seen only when their ink is followed between the dots, too.
@ inks_finer MapInks o → MapInks {
    : i w . o w
    : i h . o h
    : i wide * 2 w
    : i n * 4 * w h
    : ~ ( Vec u ) ground ( vec_with_cap [u] n )
    : ~ ( Vec u ) ink ( vec_with_cap [u] n )
    : ~ ( Vec f32 ) much ( vec_with_cap [f32] n )
    // (the contours' ink alone, for that is what is followed)
    : ~ ( Vec f32 ) brown ( vec_with_cap [f32] * w h )
    : ~ i k 0
    ~ < k * w h { ( vec_push [f32] brown ? == # i ( vec_at [u] . o ink k ) INK_CONTOUR ( vec_at [f32] . o much k ) # f32 0.0 ) = k + k 1 }
    : ( Slice f32 ) b ( slice_from_vec [f32] brown )
    = k 0
    ~ < k n {
        : i x % k wide
        : i y / k wide
        : i x0 / x 2
        : i y0 / y 2
        : i q + * y0 w x0
        ( vec_push [u] ground ( vec_at [u] . o ground q ) )
        // a quarter of a dot to this side of its middle or to that
        : f line ( __cubic b w h x0 y0 ? == & x 1 0 -0.25 0.25 ? == & y 1 0 -0.25 0.25 )
        : i own # i ( vec_at [u] . o ink q )
        ? & | == own INK_CONTOUR == own INK_NONE > line 0.05 {
            ( vec_push [u] ink # u INK_CONTOUR )
            ( vec_push [f32] much # f32 ( f_clamp line 0.0 1.0 ) )
        } {
            ( vec_push [u] ink # u ? == own INK_CONTOUR INK_NONE own )
            ( vec_push [f32] much ? == own INK_CONTOUR # f32 0.0 ( vec_at [f32] . o much q ) )
        }
        = k + k 1
    }
    ^ @ MapInks { wide * 2 h ground ink much * 2 . o fine }
}

// What lies `dx`, `dy` of a dot beside the middle of dot (x, y), as Catmull and Rom go.
@ __cubic ( Slice f32 ) v i w i h i x i y f dx f dy → f {
    : i bx ? < dx 0.0 - x 1 x
    : i by ? < dy 0.0 - y 1 y
    : f tx ? < dx 0.0 + 1.0 dx dx
    : f ty ? < dy 0.0 + 1.0 dy dy
    : ~ f sum 0.0
    : ~ i j 0
    ~ < j 4 {
        : i yy ( __within + by - j 1 h )
        : f wy ( __catmull ty j )
        : ~ i i0 0
        ~ < i0 4 { = sum + sum * * wy ( __catmull tx i0 ) # f ( slice_at [f32] v + * yy w ( __within + bx - i0 1 w ) ) = i0 + i0 1 }
        = j + j 1
    }
    ^ sum
}

@ __within i k i n → i { ^ ? < k 0 0 ? >= k n - n 1 k }

@ __catmull f t i k → f {
    ^ * 0.5 ?? k {
        0 → * t - * 2.0 t + 1.0 * t t
        1 → + 2.0 * * t t - * 3.0 t 5.0
        2 → * t + 1.0 * t - 4.0 * 3.0 t
        _ → * * t t - t 1.0
    }
}
