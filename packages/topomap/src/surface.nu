// topomap/surface.nu — a smooth land between contours whose heights are known.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `deps/vmath/src/vmath.nu`
$ `levels.nu`

// Heights on a w × h sheet, and where they are given: `held` 1.
: _Sheet { i w i h ( Vec f32 ) at ( Vec u ) held ( Vec f32 ) low ( Vec f32 ) high }

// Half as large: what is given there is the middle of what is given in four places.
@ __halved _Sheet s → _Sheet {
    : i w / + . s w 1 2
    : i h / + . s h 1 2
    : ~ _Sheet o @ _Sheet { w h ( vec_zeroed [f32] * w h ) ( vec_zeroed [u] * w h ) ( vec_zeroed [f32] * w h ) ( vec_zeroed [f32] * w h ) }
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
    : ~ i t 0
    ~ < t rounds {
        : ~ i y 0
        ~ < y h {
            : ~ i x ? == & + y t 1 0 0 1
            ~ < x w {
                : i k + * y w x
                ? == # i ( slice_at [u] held k ) 0 {
                    : i l ? > x 0 - k 1 k
                    : i r ? < x - w 1 + k 1 k
                    : i u ? > y 0 - k w k
                    : i d ? < y - h 1 + k w k
                    : f near + + + # f ( slice_at [f32] at l ) # f ( slice_at [f32] at r ) # f ( slice_at [f32] at u ) # f ( slice_at [f32] at d )
                    : ~ f v * 0.25 near
                    ? & & > x 1 > y 1 & < x - w 2 < y - h 2 {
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
    ( __relaxed s ? == depth 0 60 90 0.85 )
    ^ s
}

// Where two regions side by side are not one step apart, the map was misread or is steeper than it can show: there the
// land does not break off but goes over from the one to the other, as far on both sides as that is high.
@ __healed inout _Sheet s MapLevels l f step → v {
    : i w . s w
    : i h . s h
    : ~ ( Vec i ) open ( vec_new [i] )
    : ~ ( Vec i32 ) far ( vec_zeroed [i32] * w h )
    : ~ i y 1
    ~ < y - h 2 {
        : ~ i x 1
        ~ < x - w 2 {
            : i k + * y w x
            : i me # i ( vec_at [i32] . l of k )
            : ~ i lo 1000000
            : ~ i hi -1
            : ~ i d 0
            ~ < d 8 {
                : i r # i ( vec_at [i32] . l of + + k * w ( _dy d ) ( _dx d ) )
                ? >= r 0 { : i v ( vec_at [i] . l level r ) ? < v lo { = lo v } {} ? > v hi { = hi v } {} } {}
                // (between two places that share a side there should be a contour where the level changes)
                = d + d ? < me 0 1 2
            }
            : i mine ? >= me 0 ( vec_at [i] . l level me ) 0
            : i jump ? < hi 0 0 ? >= me 0 ( __most - hi mine - mine lo ) ? > - hi lo 1 - hi lo 0
            ? > jump 0 {
                : i r ( __least 30 + 8 * 6 jump )
                ? < # i ( vec_at [i32] far k ) r { ( vec_put [i32] far k # i32 r ) ( vec_push [i] open k ) } {}
            } {}
            = x + x 1
        }
        = y + y 1
    }
    // (each place hands on what is left of its reach)
    : ~ i k 0
    ~ < k ( vec_len [i] open ) {
        : i q ( vec_at [i] open k )
        : i left - # i ( vec_at [i32] far q ) 1
        ? > left 0 {
            : ~ i d 0
            ~ < d 8 {
                : i x + % q w ( _dx d )
                : i y2 + / q w ( _dy d )
                ? & & & > x 0 > y2 0 < x - w 1 < y2 - h 1 { : i e + * y2 w x ? < # i ( vec_at [i32] far e ) left { ( vec_put [i32] far e # i32 left ) ( vec_push [i] open e ) } {} } {}
                = d + d 2
            }
        } {}
        = k + k 1
    }
    = k 0
    ~ < k * w h {
        ? < # i ( vec_at [u] . s held k ) 2 { ( vec_put [u] . s held k # u ? > # i ( vec_at [i32] far k ) 0 0 1 ) } {}
        ( vec_put [f32] . s low k # f32 -1.0e6 )
        ( vec_put [f32] . s high k # f32 1.0e6 )
        = k + k 1
    }
    ( __relaxed s 260 0.0 )
    // and everywhere the last trace of the contours goes
    ( __smoothed s 2 )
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
                ? < # i ( vec_at [u] . s held k ) 2 {
                    : ~ f sum 0.0
                    : ~ f all 0.0
                    : ~ i d 0
                    ~ < d 9 {
                        : i nx + x - % d 3 1
                        : i ny + y - / d 3 1
                        ? ( _in w h nx ny ) { : f share ?? d { 4 → 4.0 1 → 2.0 3 → 2.0 5 → 2.0 7 → 2.0 _ → 1.0 } = sum + sum * share # f ( vec_at [f32] was + * ny w nx ) = all + all share } {}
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

// `step`: how far contours are apart, m; `foot`: the height of the lowest.
@ land_of MapInks o MapContours c MapLevels l f step f foot → MapLand {
    : i w . o w
    : i h . o h
    : ~ _Sheet s @ _Sheet { w h ( vec_zeroed [f32] * w h ) ( vec_zeroed [u] * w h ) ( vec_zeroed [f32] * w h ) ( vec_zeroed [f32] * w h ) }
    : ~ ( Vec f32 ) water ( vec_with_cap [f32] * w h )
    : ~ i k 0
    ~ < k * w h {
        : i r # i ( vec_at [i32] . l of k )
        : i x % k w
        : i y / k w
        : ~ f lo 0.0
        : ~ f hi 0.0
        : ~ f wet -1.0e9
        ? >= r 0 {
            = lo + foot * step # f ( vec_at [i] . l level r )
            = hi + lo step
            ? == # i ( vec_at [u] . o ground k ) GROUND_WATER { = wet + lo * 0.25 step ( vec_put [u] . s held k # u 2 ) ( vec_put [f32] . s at k # f32 wet ) } { ( vec_put [f32] . s at k # f32 + lo * 0.5 step ) }
        } {
            // a contour: between the levels beside it
            : ~ i least 1000000
            : ~ i most -1000000
            : ~ i d 0
            ~ < d 8 {
                : i nx + x ( _dx d )
                : i ny + y ( _dy d )
                ? ( _in w h nx ny ) { : i q # i ( vec_at [i32] . l of + * ny w nx ) ? >= q 0 { : i v ( vec_at [i] . l level q ) ? < v least { = least v } {} ? > v most { = most v } {} } {} } {}
                = d + d 1
            }
            ? > most -1 {
                = lo + foot * step # f least
                = hi + foot * step # f + most 1
                : f at ? > most least + foot * * 0.5 step # f + + least most 1 + lo * 0.5 step
                ( vec_put [f32] . s at k # f32 at )
                ? > most least { ( vec_put [u] . s held k # u 1 ) } {}
            } { = lo -1.0e6 = hi 1.0e6 ( vec_put [f32] . s at k # f32 foot ) }
        }
        : f room * 0.03 step
        ( vec_put [f32] . s low k # f32 + lo room )
        ( vec_put [f32] . s high k # f32 - hi room )
        ( vec_push [f32] water # f32 wet )
        = k + k 1
    }
    : ~ _Sheet done ( __solved s 0 )
    ( __healed done l step )
    ^ @ MapLand { w h . done at water }
}
