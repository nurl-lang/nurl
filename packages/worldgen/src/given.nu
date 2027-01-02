// worldgen/given.nu — a world whose land is given, out of a map, say, and not made up: its waters, its soil and
// what lies round it are worked out from that as for any other.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `grid.nu`
$ `terrain.nu`
$ `flow.nu`
$ `water.nu`
$ `cover.nu`
$ `world.nu`

// What the ground is: as the soil would have it; bare rock; a mire; damp; kept open; the face of a cliff.
: i SOIL_ANY 0

: i SOIL_ROCKY 1

: i SOIL_BOGGY 2

: i SOIL_MOIST 3

: i SOIL_OPEN 4

: i SOIL_CLIFF 5

// n × n places of the plan's square: heights, m; the level of the lake there, or far below 0; what the ground is.
: Given { ( Vec f32 ) height ( Vec f32 ) lake ( Vec u ) ground }

@ __at_least i a i b2 → i { ^ ? > a b2 a b2 }

@ __at_most i a i b2 → i { ^ ? < a b2 a b2 }

// How far each place is from the nearest lake, 0 in one, with `level` told on to all of them as it goes; or, without `out`,
// how far from the nearest place that is in none.
@ __far_from inout ( Vec f32 ) level i n f cell b out → ( Vec f32 ) {
    : i all * n n
    : ~ ( Vec f32 ) far ( vec_with_cap [f32] all )
    ~ l level { ( vec_push [f32] far # f32 ? == out > # f l -1.0e8 0.0 1.0e9 ) }
    // (of the lakes as they are: what is told on must not count as one)
    : ( Slice f32 ) v ( slice_from_vec [f32] far )
    : ~ i turn 0
    ~ < turn 2 {
        : ~ i q 0
        ~ < q all {
            : i k ? == turn 0 q - - all 1 q
            : i x % k n
            : i y / k n
            : i s ? == turn 0 -1 1
            ? > # f ( slice_at [f32] v k ) 0.0 {
                // (at the edge of the land there are fewer beside it)
                : ~ i from k
                : ~ f least # f ( slice_at [f32] v k )
                : ~ i d 0
                ~ < d 4 {
                    : i dx ?? d { 0 → s 1 → 0 2 → 1 _ → -1 }
                    : i dy ? == d 0 0 s
                    ? & & >= + x dx 0 < + x dx n & >= + y dy 0 < + y dy n {
                        : i e + + k dx * dy n
                        : f here + # f ( slice_at [f32] v e ) ? | == dx 0 == dy 0 cell * 1.4142135624 cell
                        ? < here least { = least here = from e } {}
                    } {}
                    = d + d 1
                }
                ? != from k { ( slice_put [f32] v k # f32 least ) ? out { ( vec_put [f32] level k ( vec_at [f32] level from ) ) } {} } {}
            } {}
            = q + q 1
        }
        = turn + turn 1
    }
    ^ far
}

// Each place the middle of the square of 2 r + 1 round it.
@ __blurred ( Vec f32 ) v i n i r → ( Vec f32 ) {
    : ~ ( Vec f32 ) a ( mem_dup v )
    : ~ i way 0
    ~ < way 2 {
        : ( Vec f32 ) was ( mem_dup a )
        : i by ? == way 0 1 n
        : i row ? == way 0 n 1
        : ~ i j 0
        ~ < j n {
            // (a sum that goes along: what comes in is added, what falls out is taken off)
            : ~ f sum 0.0
            : ~ i k - 0 r
            ~ <= k r { = sum + sum # f ( vec_at [f32] was + * j row * by ( __in_row k n ) ) = k + k 1 }
            = k 0
            ~ < k n {
                ( vec_put [f32] a + * j row * k by # f32 / sum # f + 1 * 2 r )
                = sum + sum - # f ( vec_at [f32] was + * j row * by ( __in_row + + k r 1 n ) ) # f ( vec_at [f32] was + * j row * by ( __in_row - k r n ) )
                = k + k 1
            }
            = j + j 1
        }
        = way + way 1
    }
    ^ a
}

@ __in_row i k i n → i { ^ ? < k 0 0 ? >= k n - n 1 k }

// Lakes get a bed that goes down from their shores, the land the small unevenness that no map shows.
@ world_given GpuKit kit Plan p Given g → World {
    : i n . p n
    : i all * n n
    : f cell ( plan_cell p )
    // how far each place is from the shore, below 0 outside, its corners worn off; and how high the nearest lake lies
    : ~ ( Vec f32 ) level ( mem_dup . g lake )
    : ( Vec f32 ) inside ( __far_from level n cell F )
    : ( Vec f32 ) outside ( __far_from level n cell T )
    : ~ ( Vec f32 ) shore ( vec_with_cap [f32] all )
    : ~ i q0 0
    ~ < q0 all { ( vec_push [f32] shore # f32 ( f_clamp - # f ( vec_at [f32] inside q0 ) # f ( vec_at [f32] outside q0 ) -400.0 400.0 ) ) = q0 + q0 1 }
    : i worn ( __at_least 1 # i ( float_round / 6.0 cell ) )
    = shore ( __blurred ( __blurred shore n worn ) n worn )
    // the water goes on under the land beside it: a lake ends where the land comes out of it, and nowhere else
    : f under + * 1.5 cell # f worn
    : ~ ( Vec f32 ) lake ( mem_dup . g lake )
    = q0 0
    ~ < q0 all { ? & < # f ( vec_at [f32] lake q0 ) -1.0e8 & < # f ( vec_at [f32] outside q0 ) * 2.5 cell > # f ( vec_at [f32] shore q0 ) - 0.0 * 2.0 under { ( vec_put [f32] lake q0 ( vec_at [f32] level q0 ) ) } {} = q0 + q0 1 }
    : ~ ( Vec f32 ) land ( vec_with_cap [f32] all )
    : i s + . p seed 8800
    : ~ i k 0
    ~ < k all {
        : f x * cell # f % k n
        : f z * cell # f / k n
        : f lv # f ( vec_at [f32] level k )
        : f y # f ( vec_at [f32] . g height k )
        : f off # f ( vec_at [f32] shore k )
        : V3 at ( v3 x 0.0 z )
        : i kind # i ( vec_at [u] . g ground k )
        : f rough ? == kind SOIL_BOGGY 0.10 ? == kind SOIL_OPEN 0.18 ? | == kind SOIL_ROCKY == kind SOIL_CLIFF 1.10 0.55
        : f uneven * rough + ( fbm3 s ( v3_scale at 0.045 ) 4 2.1 0.5 ) * 0.4 ( fbm3 + s 5 ( v3_scale at 0.21 ) 2 2.0 0.5 )
        // (the bed goes down from the shore; the land beside it lies above the water, and further off it may go down again)
        : f bed - lv ( f_min 11.0 + * 0.13 off ( f_min 0.25 * 0.1 off ) )
        // (that holds the water in, and has nothing to say some thirty metres off)
        : f dry + y * uneven ( f_smoothstep 2.0 -14.0 off )
        : f bank + lv ? > off -12.0 ( f_min 0.5 * -0.05 off ) + 0.5 * 0.25 + off 12.0
        ( vec_push [f32] land # f32 ? < lv -1.0e8 + y uneven ? > off 0.0 bed ( f_lerp dry ( f_max bank dry ) ( f_smoothstep -36.0 -12.0 off ) ) )
        = k + k 1
    }
    : Flow w ( flow_of land n cell 0 0.0 )
    : Waters made ( _waters_with kit land w ( __given_lakes lake n cell ) n cell 0.0 )
    : ~ ( Vec f32 ) moist ( mem_dup . made moist )
    = k 0
    ~ < k all {
        : i kind # i ( vec_at [u] . g ground k )
        : f m # f ( vec_at [f32] moist k )
        ( vec_put [f32] moist k # f32 ?? kind { 2 → ( f_max m 0.90 ) 3 → ( f_max m 0.74 ) 1 → ( f_min m 0.22 ) 5 → ( f_min m 0.10 ) 4 → ( f_clamp m 0.35 0.60 ) _ → ( f_min m 0.68 ) } )
        = k + k 1
    }
    : ~ Waters waters made
    = . waters moist ( grid_down kit ( grid_blur kit ( grid_up kit moist ) n 2 1.0 ) )
    : ~ ( Vec u ) kinds ( cover_make kit p waters )
    = k 0
    ~ < k all {
        ? & == # i ( vec_at [u] . g ground k ) SOIL_ROCKY < # f ( vec_at [f32] . g lake k ) -1.0e8 {
            // (rock shows through moss and thin soil, here more and there less, and never all of it: that is a cliff)
            : f x * cell # f % k n
            : f z * cell # f / k n
            : f bare ( f_clamp + 0.72 * 0.9 ( fbm3 + s 9 ( v3 * 0.06 x 0.0 * 0.06 z ) 3 2.0 0.5 ) 0.25 0.94 )
            : f left - 1.0 bare
            ( vec_put [u] kinds * 4 k # u # i * 255.0 bare )
            ( vec_put [u] kinds + * 4 k 1 # u # i * 255.0 * 0.6 left )
            ( vec_put [u] kinds + * 4 k 2 # u # i * 255.0 * 0.4 left )
            ( vec_put [u] kinds + * 4 k 3 # u 0 )
        } {}
        // (and steep ground that nobody called a cliff keeps a little soil: by that the two are told apart)
        : i bare0 # i ( vec_at [u] kinds * 4 k )
        ? & > bare0 238 != # i ( vec_at [u] . g ground k ) SOIL_CLIFF { ( vec_put [u] kinds * 4 k # u 238 ) ( vec_put [u] kinds + * 4 k 1 # u ( __at_most 255 + # i ( vec_at [u] kinds + * 4 k 1 ) - bare0 238 ) ) } {}
        // (a cliff is rock and nothing else: nobody finds a hold there)
        ? == # i ( vec_at [u] . g ground k ) SOIL_CLIFF { ( vec_put [u] kinds * 4 k # u 255 ) ( vec_put [u] kinds + * 4 k 1 # u 0 ) ( vec_put [u] kinds + * 4 k 2 # u 0 ) ( vec_put [u] kinds + * 4 k 3 # u 0 ) } {}
        ? == # i ( vec_at [u] . g ground k ) SOIL_OPEN { ( vec_put [u] kinds * 4 k # u 0 ) ( vec_put [u] kinds + * 4 k 1 # u 205 ) ( vec_put [u] kinds + * 4 k 2 # u 50 ) ( vec_put [u] kinds + * 4 k 3 # u 0 ) } {}
        = k + k 1
    }
    ^ @ World { p . waters land . waters water . waters moist . waters near kinds . waters lake . waters levels . waters sizes . waters rivers }
}

// The lakes by number, as waters that were found have them.
@ __given_lakes ( Vec f32 ) level i n f cell → Lakes {
    : i all * n n
    : ~ ( Vec i32 ) of ( vec_zeroed [i32] all )
    : ~ ( Vec f ) levels ( vec_new [f] )
    : ~ ( Vec f ) sizes ( vec_new [f] )
    ( vec_push [f] levels 0.0 )
    ( vec_push [f] sizes 0.0 )
    : ~ i k 0
    ~ < k all {
        : f lv # f ( vec_at [f32] level k )
        ? & > lv -1.0e8 == # i ( vec_at [i32] of k ) 0 {
            : i id ( vec_len [f] levels )
            : ~ ( Vec i ) heap ( vec_new [i] )
            ( vec_push [i] heap k )
            ( vec_put [i32] of k # i32 id )
            : ~ i at 0
            ~ < at ( vec_len [i] heap ) {
                : i c ( vec_at [i] heap at )
                : i x % c n
                : i z / c n
                : ~ i j 0
                ~ < j 9 {
                    : i a + x - % j 3 1
                    : i b2 + z - / j 3 1
                    ? & & & >= a 0 >= b2 0 < a n < b2 n {
                        : i q + * b2 n a
                        ? & == # i ( vec_at [i32] of q ) 0 == # f ( vec_at [f32] level q ) lv { ( vec_put [i32] of q # i32 id ) ( vec_push [i] heap q ) } {}
                    } {}
                    = j + j 1
                }
                = at + at 1
            }
            ( vec_push [f] levels lv )
            ( vec_push [f] sizes * * cell cell # f ( vec_len [i] heap ) )
        } {}
        = k + k 1
    }
    ^ @ Lakes { of levels sizes }
}
