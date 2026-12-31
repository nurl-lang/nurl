// worldgen/flow.nu — which way water runs: every hollow filled to its brim, each
// place's way down, and how much land drains through it.
//
// The land is flooded from its border inwards, always from the lowest place reached so
// far (Barnes et al. 2014). Places wait in a row for each height step, so that the
// whole flood takes time in proportion to the land.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`

// `fill`: the height water would stand at (the land's own where it runs off); `down`:
// the place it goes to, -1 at the border; `order`: all places, each behind the one it
// drains to; `area`: what drains through it, m².
: Flow { ( Vec f32 ) fill ( Vec i32 ) down ( Vec i32 ) order ( Vec f32 ) area }

: i _STEPS 262144

// What is known of a place while the land is flooded, side by side: its neighbours are
// looked at together. `down` is _NEW until the water comes there; `next` is the place that
// waits behind it in its row, + 1, 0 for none, and _DONE once its own turn is over.
: _Place { f32 land f32 fill i32 down i32 next }

: i _NEW -2

: i _DONE -1

// `loose`: how far from the steepest a way down may be, 0 … 1, by `seed`; it breaks the
// eight directions of the grid. A flat then rises a little towards its far end, by a way
// that winds; with 0 a filled hollow is level.
@ flow_of ( Vec f32 ) land i n f cell i seed f loose → Flow {
    : i all * n n
    : ( Vec i32 ) orderv ( vec_zeroed [i32] all )
    : ( Vec _Place ) placev ( vec_with_cap [_Place] all )
    : ( Vec i32 ) headv ( vec_zeroed [i32] _STEPS )
    : ( Vec i32 ) tailv ( vec_zeroed [i32] _STEPS )
    : ( Slice f32 ) h ( slice_from_vec [f32] land )
    : ( Slice i32 ) order ( slice_from_vec [i32] orderv )
    : ( Slice i32 ) head ( slice_from_vec [i32] headv )
    : ( Slice i32 ) tail ( slice_from_vec [i32] tailv )
    : ~ f lo 1.0e30
    : ~ f hi -1.0e30
    : ~ i k 0
    ~ < k all {
        : f32 y ( slice_at [f32] h k )
        ( vec_push [_Place] placev @ _Place { y y # i32 _NEW # i32 0 } )
        : f x # f y
        ? < x lo { = lo x } {}
        ? > x hi { = hi x } {}
        = k + k 1
    }
    : ( Slice _Place ) at ( slice_from_vec [_Place] placev )
    : f to / # f - _STEPS 2 ( f_max 1.0e-6 - hi lo )
    = k 0
    ~ < k all {
        : i x % k n
        : i z / k n
        ? | | == x 0 == z 0 | == x - n 1 == z - n 1 {
            : f32 y ( slice_at [f32] h k )
            ( slice_put [_Place] at k @ _Place { y y # i32 -1 # i32 0 } )
            ( __wait head tail at # i * to - # f y lo k )
        } {}
        = k + k 1
    }
    : f tiny * loose * 0.012 cell
    : f diag / 1.0 1.4142135623730951
    : ~ i done 0
    : ~ i step 0
    ~ < step _STEPS {
        : i c - # i ( slice_at [i32] head step ) 1
        ? < c 0 { = step + step 1 continue } {}
        : _Place me ( slice_at [_Place] at c )
        : i nx # i . me next
        ( slice_put [i32] head step # i32 nx )
        ? == nx 0 { ( slice_put [i32] tail step # i32 0 ) } {}
        ( slice_put [i32] order done # i32 c )
        = done + done 1
        : i x % c n
        : i z / c n
        : f fc # f . me fill
        : b dry <= fc # f . me land
        : b inside >= # i . me down 0
        : ~ f best 0.0
        : ~ i to_ # i . me down
        : ~ i j 0
        ~ < j 9 {
            : i dx - % j 3 1
            : i dz - / j 3 1
            : i a + x dx
            : i b + z dz
            ? & & & & != j 4 >= a 0 >= b 0 < a n < b n {
                : i q + * b n a
                : _Place o ( slice_at [_Place] at q )
                ? == # i . o down _NEW {
                    : f hq # f . o land
                    : f lift ? > loose 0.0 + fc * tiny ( hash_u01 ( hash3 seed q 77 0 ) ) fc
                    : f fq ? > hq lift hq lift
                    ( slice_put [_Place] at q @ _Place { . o land # f32 fq # i32 c # i32 0 } )
                    ( __wait head tail at # i * to - fq lo q )
                } {
                    ? & & == # i . o next _DONE dry inside {
                        : ~ f fall - fc # f . o fill
                        ? == & j 1 0 { = fall * fall diag } {}
                        ? > loose 0.0 { = fall * fall - 1.0 * loose ( hash_u01 ( hash3 seed c j 0 ) ) } {}
                        ? > fall best { = best fall = to_ q } {}
                    } {}
                }
            } {}
            = j + j 1
        }
        ( slice_put [_Place] at c @ _Place { . me land . me fill # i32 to_ # i32 _DONE } )
    }
    : ( Vec f32 ) fillv ( vec_with_cap [f32] all )
    : ( Vec i32 ) downv ( vec_with_cap [i32] all )
    ~ q placev { ( vec_push [f32] fillv . q fill ) ( vec_push [i32] downv . q down ) }
    : ( Vec f32 ) areav ( vec_zeroed [f32] all )
    : ( Slice f32 ) area ( slice_from_vec [f32] areav )
    : ( Slice i32 ) down ( slice_from_vec [i32] downv )
    : f32 one # f32 * cell cell
    = k - all 1
    ~ >= k 0 {
        : i c # i ( slice_at [i32] order k )
        : f32 a + one ( slice_at [f32] area c )
        ( slice_put [f32] area c a )
        : i d # i ( slice_at [i32] down c )
        ? >= d 0 { ( slice_put [f32] area d + a ( slice_at [f32] area d ) ) } {}
        = k - k 1
    }
    ^ @ Flow { fillv downv orderv areav }
}

inline @ __wait ( Slice i32 ) head ( Slice i32 ) tail ( Slice _Place ) at i step0 i k → v {
    // (a lake's way out is lifted a little each step, and may end above the highest land)
    : i step ? < step0 _STEPS step0 - _STEPS 1
    : i32 me # i32 + k 1
    : i last # i ( slice_at [i32] tail step )
    ? == last 0 { ( slice_put [i32] head step me ) } {
        : _Place p ( slice_at [_Place] at - last 1 )
        ( slice_put [_Place] at - last 1 @ _Place { . p land . p fill . p down me } )
    }
    ( slice_put [i32] tail step me )
}
