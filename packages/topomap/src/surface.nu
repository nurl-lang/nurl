// topomap/surface.nu — a smooth land between contours whose heights are known.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `levels.nu`

// Heights on a w × h sheet, and where they are given: `held` 1; `cut` 1 where a cliff runs, over which nothing is
// smooth.
: _Sheet { i w i h ( Vec f32 ) at ( Vec u ) held ( Vec f32 ) low ( Vec f32 ) high ( Vec u ) cut }

// Half as large: what is given there is the middle of what is given in four places.
@ __halved _Sheet s → _Sheet {
    : i w / + . s w 1 2
    : i h / + . s h 1 2
    : ~ _Sheet o @ _Sheet { w h ( vec_zeroed [f32] * w h ) ( vec_zeroed [u] * w h ) ( vec_zeroed [f32] * w h ) ( vec_zeroed [f32] * w h ) ( vec_zeroed [u] * w h ) }
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            : ~ f sum 0.0
            : ~ i n 0
            : ~ f all 0.0
            : ~ f lo 1.0e9
            : ~ f hi -1.0e9
            : ~ i m 0
            : ~ i q 0
            ~ < q 4 {
                : i a + * 2 x & q 1
                : i b2 + * 2 y / q 2
                ? & < a . s w < b2 . s h {
                    : i k + * b2 . s w a
                    : f v # f ( vec_at [f32] . s at k )
                    ? > # i ( vec_at [u] . s held k ) 0 { = sum + sum v = n + n 1 } {}
                    = all + all v
                    ? > # i ( vec_at [u] . s cut k ) 0 { ( vec_put [u] . o cut + * y w x # u 1 ) } {}
                    = m + m 1
                    = lo ( f_min lo # f ( vec_at [f32] . s low k ) )
                    = hi ( f_max hi # f ( vec_at [f32] . s high k ) )
                } {}
                = q + q 1
            }
            : i k + * y w x
            ( vec_put [f32] . o at k # f32 ? > n 0 / sum # f n / all # f m )
            ( vec_put [u] . o held k # u ? > n 0 1 0 )
            ( vec_put [f32] . o low k # f32 lo )
            ( vec_put [f32] . o high k # f32 hi )
            = x + x 1
        }
        = y + y 1
    }
    ^ o
}

// Each free place as its neighbours would have it: bent as little as can be, like a thin plate, and flat where there is
// little to bend; never out of the heights that the contours round it allow.
@ __relaxed inout _Sheet s i rounds f stiff → v {
    : i w . s w
    : i h . s h
    : ( Slice f32 ) at ( slice_from_vec [f32] . s at )
    : ( Slice u ) held ( slice_from_vec [u] . s held )
    : ( Slice f32 ) low ( slice_from_vec [f32] . s low )
    : ( Slice f32 ) high ( slice_from_vec [f32] . s high )
    : ( Slice u ) cut ( slice_from_vec [u] . s cut )
    : ~ i t 0
    ~ < t rounds {
        : ~ i y 0
        ~ < y h {
            : ~ i x ? == & + y t 1 0 0 1
            ~ < x w {
                : i k + * y w x
                ? == # i ( slice_at [u] held k ) 0 {
                    // (beyond a cliff's edge the land is as it is at the edge)
                    : i l ? & > x 0 == # i ( slice_at [u] cut - k ? > x 0 1 0 ) 0 - k 1 k
                    : i r ? & < x - w 1 == # i ( slice_at [u] cut + k ? < x - w 1 1 0 ) 0 + k 1 k
                    : i u ? & > y 0 == # i ( slice_at [u] cut - k ? > y 0 w 0 ) 0 - k w k
                    : i d ? & < y - h 1 == # i ( slice_at [u] cut + k ? < y - h 1 w 0 ) 0 + k w k
                    : b free & & != l k != r k & != u k != d k
                    : f near + + + # f ( slice_at [f32] at l ) # f ( slice_at [f32] at r ) # f ( slice_at [f32] at u ) # f ( slice_at [f32] at d )
                    : ~ f v * 0.25 near
                    ? & & free & > x 1 > y 1 & & < x - w 2 < y - h 2 ( __uncut cut k w ) {
                        : f cross + + + # f ( slice_at [f32] at - u 1 ) # f ( slice_at [f32] at + u 1 ) # f ( slice_at [f32] at - d 1 ) # f ( slice_at [f32] at + d 1 )
                        : f far + + + # f ( slice_at [f32] at - k 2 ) # f ( slice_at [f32] at + k 2 ) # f ( slice_at [f32] at - k * 2 w ) # f ( slice_at [f32] at + k * 2 w )
                        = v ( f_lerp v * 0.05 - - * 8.0 near * 2.0 cross far stiff )
                    } {}
                    ( slice_put [f32] at k # f32 ( f_clamp v # f ( slice_at [f32] low k ) # f ( slice_at [f32] high k ) ) )
                } {}
                = x + x 2
            }
            = y + y 1
        }
        = t + t 1
    }
}

// Is there no cliff two places away either?
@ __uncut ( Slice u ) cut i k i w → b {
    ^ == 0 + + + + + + + # i ( slice_at [u] cut - - k w 1 ) # i ( slice_at [u] cut + - k w 1 ) # i ( slice_at [u] cut - + k w 1 ) # i ( slice_at [u] cut + + k w 1 ) # i ( slice_at [u] cut - k 2 ) # i ( slice_at [u] cut + k 2 ) # i ( slice_at [u] cut - k * 2 w ) # i ( slice_at [u] cut + k * 2 w )
}

@ __solved _Sheet s0 i depth → _Sheet {
    : ~ _Sheet s s0
    ? & > . s w 12 > . s h 12 {
        : _Sheet rough ( __solved ( __halved s ) + depth 1 )
        : ~ i k 0
        ~ < k * . s w . s h {
            ? == # i ( vec_at [u] . s held k ) 0 {
                : f x ( f_clamp * 0.5 - # f % k . s w 0.5 0.0 # f - . rough w 1 )
                : f y ( f_clamp * 0.5 - # f / k . s w 0.5 0.0 # f - . rough h 1 )
                : i x0 # i x
                : i y0 # i y
                : i x1 ? < x0 - . rough w 1 + x0 1 x0
                : i y1 ? < y0 - . rough h 1 + y0 1 y0
                : f a - x # f x0
                : f top ( f_lerp # f ( vec_at [f32] . rough at + * y0 . rough w x0 ) # f ( vec_at [f32] . rough at + * y0 . rough w x1 ) a )
                : f bottom ( f_lerp # f ( vec_at [f32] . rough at + * y1 . rough w x0 ) # f ( vec_at [f32] . rough at + * y1 . rough w x1 ) a )
                ( vec_put [f32] . s at k # f32 ( f_lerp top bottom - y # f y0 ) )
            } {}
            = k + k 1
        }
    } {}
    ( __relaxed s ? == depth 0 80 400 ? == depth 0 0.96 0.998 )
    ^ s
}

// A cliff is at least `least` high: where the contours tell of less, the land above it is lifted and that below it let
// down, the less the further off. Its own places belong to its upper edge.
@ __broken_off inout _Sheet s Cliffs c f least i fine → v {
    : i w . s w
    : i h . s h
    : ~ ( Vec f32 ) by ( vec_zeroed [f32] * w h )
    : ~ ( Vec u ) set ( vec_zeroed [u] * w h )
    : ~ ( Vec i ) all ( vec_new [i] )
    : ~ i k 0
    ~ < k * w h { ? > # i ( vec_at [u] . c on k ) 0 { ( vec_push [i] all k ) } {} = k + k 1 }
    ? == ( vec_len [i] all ) 0 { ^ } {}
    ~ q all {
        : i up ( __side_of s c q -1.0 )
        : i low ( __side_of s c q 1.0 )
        ? & >= up 0 >= low 0 {
            : f lacks - least - # f ( vec_at [f32] . s at up ) # f ( vec_at [f32] . s at low )
            ? > lacks 0.0 {
                // (half of it on each side; but water stays where it is)
                : f above ? == # i ( vec_at [u] . s held low ) 2 1.0 ? == # i ( vec_at [u] . s held up ) 2 0.0 0.5
                ( vec_put [f32] by up # f32 ( f_max # f ( vec_at [f32] by up ) * above lacks ) )
                ( vec_put [f32] by low # f32 ( f_min # f ( vec_at [f32] by low ) * - above 1.0 lacks ) )
                ( vec_put [u] set up # u 1 )
                ( vec_put [u] set low # u 1 )
            } {}
        } {}
    }
    // how much it is moved goes out from there, a little less at each step, and not over the cliff nor into water
    : ~ i turn 0
    ~ < turn * 30 fine {
        : ( Vec f32 ) was ( mem_dup by )
        = k w
        ~ < k - * w h w {
            ? & & == # i ( vec_at [u] set k ) 0 == # i ( vec_at [u] . s cut k ) 0 < # i ( vec_at [u] . s held k ) 2 {
                : ~ f sum 0.0
                : ~ i d 0
                ~ < d 8 {
                    : i x + % k w ( _dx d )
                    : i y + / k w ( _dy d )
                    : i q ? ( _in w h x y ) + * y w x k
                    ? & != q k == # i ( vec_at [u] . s cut q ) 0 { = sum + sum # f ( vec_at [f32] was q ) } {} = d + d 2 }
                ( vec_put [f32] by k # f32 * 0.2485 sum )
            } {}
            = k + k 1
        }
        = turn + turn 1
    }
    = k 0
    ~ < k * w h { ? < # i ( vec_at [u] . s held k ) 2 { ( vec_put [f32] . s at k # f32 + # f ( vec_at [f32] . s at k ) # f ( vec_at [f32] by k ) ) } {} = k + k 1 }
    ~ q all { : i up ( __side_of s c q -1.0 ) ? >= up 0 { ( vec_put [f32] . s at q ( vec_at [f32] . s at up ) ) } {} }
}

// The first place beside a cliff's, on the side it falls to (1) or the other (-1); -1 where there is none near.
@ __side_of _Sheet s Cliffs c i q f way → i {
    : f dx * way # f ( vec_at [f32] . c dx q )
    : f dy * way # f ( vec_at [f32] . c dy q )
    : ~ i n 1
    ~ < n 6 {
        : i x # i + + # f % q . s w * dx # f n 0.5
        : i y # i + + # f / q . s w * dy # f n 0.5
        ? ( _in . s w . s h x y ) { : i e + * y . s w x ? == # i ( vec_at [u] . s cut e ) 0 { ^ e } {} } { ^ -1 }
        = n + n 1
    }
    ^ -1
}

@ __most i a i b → i { ^ ? > a b a b }

@ __least i a i b → i { ^ ? < a b a b }

// Each place a little more like those round it; waters stay.
@ __smoothed inout _Sheet s i rounds → v {
    : i w . s w
    : i h . s h
    : ~ i t 0
    ~ < t rounds {
        : ( Vec f32 ) was ( mem_dup . s at )
        : ~ i y 0
        ~ < y h {
            : ~ i x 0
            ~ < x w {
                : i k + * y w x
                ? & < # i ( vec_at [u] . s held k ) 2 == # i ( vec_at [u] . s cut k ) 0 {
                    : ~ f sum 0.0
                    : ~ f all 0.0
                    : ~ i d 0
                    ~ < d 9 {
                        : i nx + x - % d 3 1
                        : i ny + y - / d 3 1
                        ? & ( _in w h nx ny ) == # i ( vec_at [u] . s cut + * ? ( _in w h nx ny ) ny y w ? ( _in w h nx ny ) nx x ) 0 { : f share ?? d { 4 → 4.0 1 → 2.0 3 → 2.0 5 → 2.0 7 → 2.0 _ → 1.0 } = sum + sum * share # f ( vec_at [f32] was + * ny w nx ) = all + all share } {}
                        = d + d 1
                    }
                    ( vec_put [f32] . s at k # f32 / sum all )
                } {}
                = x + x 1
            }
            = y + y 1
        }
        = t + t 1
    }
}

// The land and its waters, m, in the picture's places: `water` is the height of the water there, or far below where
// there is none.
: MapLand { i w i h ( Vec f32 ) height ( Vec f32 ) water }

// The lowest and the highest of the lines that one sees from each place, as levels: looked for along rows, columns and both
// ways aslant, and no further than a cliff. `level`: that of each place on a line or a water, far below where there is
// none.
@ __seen_round ( Vec f32 ) level ( Vec u ) cut i w i h inout ( Vec f32 ) low inout ( Vec f32 ) high → v {
    : ( Slice f32 ) at ( slice_from_vec [f32] level )
    : ( Slice f32 ) lo ( slice_from_vec [f32] low )
    : ( Slice f32 ) hi ( slice_from_vec [f32] high )
    : ~ i way 0
    ~ < way 8 {
        : i dx ( _dx way )
        : i dy ( _dy way )
        // (what was seen last from the place before, so that one goes over the sheet in that way)
        : ~ ( Vec f32 ) last ( vec_with_cap [f32] * w h )
        : ~ i k 0
        ~ < k * w h { ( vec_push [f32] last # f32 -1.0e9 ) = k + k 1 }
        : ( Slice f32 ) v ( slice_from_vec [f32] last )
        : b back | < dy 0 & == dy 0 < dx 0
        : ~ i n 0
        ~ < n * w h {
            : i q ? back - - * w h 1 n n
            : i x - % q w dx
            : i y - / q w dy
            : f here # f ( slice_at [f32] at q )
            : f came ? ( _in w h x y ) # f ( slice_at [f32] v + * y w x ) -1.0e9
            : f now ? > # i ( vec_at [u] cut q ) 0 -1.0e9 ? > here -1.0e8 here came
            ( slice_put [f32] v q # f32 now )
            ? > now -1.0e8 { ( slice_put [f32] lo q # f32 ( f_min now # f ( slice_at [f32] lo q ) ) ) ( slice_put [f32] hi q # f32 ( f_max now # f ( slice_at [f32] hi q ) ) ) } {}
            = n + n 1
        }
        = way + way 1
    }
}

// `step`: how far contours are apart, m; `foot`: the height of the lowest; `least`: how high a cliff is at least.
@ land_of MapInks o MapContours c MapLevels l Cliffs cliffs f step f foot f least → MapLand {
    : i w . o w
    : i h . o h
    : i lines ( vec_len [MapLine] . c lines )
    : ~ _Sheet s @ _Sheet { w h ( vec_zeroed [f32] * w h ) ( vec_zeroed [u] * w h ) ( vec_with_cap [f32] * w h ) ( vec_with_cap [f32] * w h ) ( mem_dup . cliffs on ) }
    : ~ ( Vec f32 ) water ( vec_with_cap [f32] * w h )
    // the levels of what is known: contours, and waters between two
    : ~ ( Vec f32 ) level ( vec_with_cap [f32] * w h )
    : ~ i k 0
    ~ < k * w h {
        : i line # i ( vec_at [i32] . c of k )
        : i in # i ( vec_at [i32] . l water k )
        : ~ f here -1.0e9
        ? >= in 0 {
            : MapWater it ( vec_at [MapWater] . l waters in )
            = here ? >= . it told 0.0 - / . it told step # f . l lowest + 0.3 # f ( vec_at [i] . l level + lines in )
            ( vec_put [u] . s held k # u 2 )
        } { ? >= line 0 { = here # f ( vec_at [i] . l level line ) ( vec_put [u] . s held k # u 1 ) } {} }
        ( vec_push [f32] level # f32 here )
        ( vec_push [f32] water # f32 ? >= in 0 + foot * step here -1.0e9 )
        ( vec_push [f32] . s low # f32 1.0e9 )
        ( vec_push [f32] . s high # f32 -1.0e9 )
        = k + k 1
    }
    // a contour goes on over its gaps, if both sides of them are as high
    ~ j . c joins {
        ? == ( vec_at [i] . l level . j a ) ( vec_at [i] . l level . j b ) {
            ~ q . j way { ? & < # f ( vec_at [f32] level q ) -1.0e8 == # i ( vec_at [u] . s cut q ) 0 { ( vec_put [f32] level q # f32 # f ( vec_at [i] . l level . j a ) ) ( vec_put [u] . s held q # u 1 ) } {} }
        } {}
    }
    ( __seen_round level . s cut w h . s low . s high )
    // (where all that one sees is as high, and dry: the height of that, by which tops are told from hollows)
    : ~ ( Vec f32 ) even ( vec_with_cap [f32] * w h )
    = k 0
    ~ < k * w h {
        : ~ f lo # f ( vec_at [f32] . s low k )
        : ~ f hi # f ( vec_at [f32] . s high k )
        : f here # f ( vec_at [f32] level k )
        ( vec_push [f32] even # f32 ? & & > lo -1.0e8 < ( float_abs - hi lo ) 0.01 == # i ( vec_at [u] . o ground k ) GROUND_WOOD + foot * step lo -1.0e9 )
        // (beyond the contours that one sees the land goes up or down by less than a step: or there would be another. Where
        // there is none to be seen it may lie anywhere)
        ? > lo hi { = lo 0.0 = hi 1000.0 } { = lo - lo 0.9 = hi + hi 0.9 }
        ? > # i ( vec_at [u] . s cut k ) 0 { ( vec_put [u] . s held k # u 0 ) } {}
        ( vec_put [f32] . s low k # f32 + foot * step lo )
        ( vec_put [f32] . s high k # f32 + foot * step hi )
        ( vec_put [f32] . s at k # f32 + foot * step ? > here -1.0e8 here * 0.5 + lo ( f_min hi + lo 2.8 ) )
        = k + k 1
    }
    : ~ _Sheet done ( __solved s 0 )
    // a plate lies nearly flat over the top of a hill, and a hill does not: what little it bends there is made more of, up to
    // a part of a step
    = k 0
    ~ < k * w h {
        : f flat # f ( vec_at [f32] even k )
        ? & > flat -1.0e8 == # i ( vec_at [u] . done held k ) 0 {
            : f most * 0.55 step
            : f bends / * 12.0 - # f ( vec_at [f32] . done at k ) flat most
            ( vec_put [f32] . done at k # f32 + flat / * most bends ( float_sqrt + 1.0 * bends bends ) )
        } {}
        = k + k 1
    }
    ( __smoothed done * 8 . o fine )
    ( __broken_off done cliffs least . o fine )
    ( __smoothed done . o fine )
    ^ @ MapLand { w h . done at water }
}
