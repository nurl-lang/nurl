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

// `loose`: how far from the steepest a way down may be, 0 … 1, by `seed`; it breaks the
// eight directions of the grid. A flat then rises a little towards its far end, by a way
// that winds; with 0 a filled hollow is level.
@ flow_of ( Vec f32 ) land i n f cell i seed f loose → Flow {
    : i all * n n
    : ( Vec f32 ) fillv ( vec_clone [f32] land )
    : ( Vec i32 ) downv ( vec_zeroed [i32] all )
    : ( Vec i32 ) orderv ( vec_zeroed [i32] all )
    : ( Vec f32 ) areav ( vec_zeroed [f32] all )
    : ( Vec i32 ) nextv ( vec_zeroed [i32] all )
    : ( Vec u ) statev ( vec_zeroed [u] all )
    : ( Vec i32 ) headv ( vec_zeroed [i32] _STEPS )
    : ( Vec i32 ) tailv ( vec_zeroed [i32] _STEPS )
    : ( Slice f32 ) h ( slice_from_vec [f32] land )
    : ( Slice f32 ) fill ( slice_from_vec [f32] fillv )
    : ( Slice i32 ) down ( slice_from_vec [i32] downv )
    : ( Slice i32 ) order ( slice_from_vec [i32] orderv )
    : ( Slice f32 ) area ( slice_from_vec [f32] areav )
    // places are numbered from 1 in the rows: 0 is the end of one
    : ( Slice i32 ) next ( slice_from_vec [i32] nextv )
    : ( Slice i32 ) head ( slice_from_vec [i32] headv )
    : ( Slice i32 ) tail ( slice_from_vec [i32] tailv )
    : ( Slice u ) state ( slice_from_vec [u] statev )
    : ~ f lo 1.0e30
    : ~ f hi -1.0e30
    : ~ i k 0
    ~ < k all { : f x # f ( slice_at [f32] h k ) ? < x lo { = lo x } {} ? > x hi { = hi x } {} = k + k 1 }
    : f to / # f - _STEPS 2 ( f_max 1.0e-6 - hi lo )
    = k 0
    ~ < k all {
        : i x % k n
        : i z / k n
        ? | | == x 0 == z 0 | == x - n 1 == z - n 1 {
            ( slice_put [i32] down k # i32 -1 )
            ( slice_put [u] state k # u 1 )
            ( __wait head tail next # i * to - # f ( slice_at [f32] h k ) lo k )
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
        : i nx # i ( slice_at [i32] next c )
        ( slice_put [i32] head step # i32 nx )
        ? == nx 0 { ( slice_put [i32] tail step # i32 0 ) } {}
        ( slice_put [u] state c # u 2 )
        ( slice_put [i32] order done # i32 c )
        = done + done 1
        : i x % c n
        : i z / c n
        : f fc # f ( slice_at [f32] fill c )
        : b dry <= fc # f ( slice_at [f32] h c )
        : b inside >= # i ( slice_at [i32] down c ) 0
        : ~ f best 0.0
        : ~ i to_ -1
        : ~ i j 0
        ~ < j 9 {
            : i dx - % j 3 1
            : i dz - / j 3 1
            : i a + x dx
            : i b + z dz
            ? & & & & != j 4 >= a 0 >= b 0 < a n < b n {
                : i q + * b n a
                : i st # i ( slice_at [u] state q )
                ? == st 0 {
                    ( slice_put [u] state q # u 1 )
                    ( slice_put [i32] down q # i32 c )
                    : f hq # f ( slice_at [f32] h q )
                    : f lift ? > loose 0.0 + fc * tiny ( hash_u01 ( hash3 seed q 77 0 ) ) fc
                    : f fq ? > hq lift hq lift
                    ( slice_put [f32] fill q # f32 fq )
                    ( __wait head tail next # i * to - fq lo q )
                } {
                    ? & & == st 2 dry inside {
                        : ~ f fall - fc # f ( slice_at [f32] fill q )
                        ? == & j 1 0 { = fall * fall diag } {}
                        ? > loose 0.0 { = fall * fall - 1.0 * loose ( hash_u01 ( hash3 seed c j 0 ) ) } {}
                        ? > fall best { = best fall = to_ q } {}
                    } {}
                }
            } {}
            = j + j 1
        }
        ? >= to_ 0 { ( slice_put [i32] down c # i32 to_ ) } {}
    }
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

inline @ __wait ( Slice i32 ) head ( Slice i32 ) tail ( Slice i32 ) next i step0 i k → v {
    // (a lake's way out is lifted a little each step, and may end above the highest land)
    : i step ? < step0 _STEPS step0 - _STEPS 1
    : i32 me # i32 + k 1
    : i last # i ( slice_at [i32] tail step )
    ? == last 0 { ( slice_put [i32] head step me ) } { ( slice_put [i32] next - last 1 me ) }
    ( slice_put [i32] tail step me )
}
