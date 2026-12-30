// packages/video/src/enc_kept.nu — a coded picture, kept to predict from.
//
// Beside the samples it holds the three pictures that lie half a sample to
// the right, down, and both, so that a search only has to look. All go on
// past the edges, as the standard says a picture does. It is handed out row
// by row while it is made: a picture that refers to it can begin long before
// it is finished.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `stdlib/std/thread.nu`
$ `h264_state.nu`
$ `h264_inter.nu`
$ `enc_state.nu`

: E4Kept {
    ( Front u ) samples
    ( Front i32 ) motion
    i uid
    i poc
    i num  // frame_num
}

// Two rows of macroblocks before the first one and two behind the last.
: i E4_MARGIN 2

: E4Pools { ( FrontPool u ) samples ( FrontPool i32 ) motion }

@ _e4_pools i keep → E4Pools { ^ @ E4Pools { ( front_pool [u] keep ) ( front_pool [i32] keep ) } }

inline @ _e4_step i w → i { ^ + * 16 w * 2 E4_PAD }

@ _e4_kept_samples E4Pools pools i w i h → ( FrontWriter u ) {
    : i step ( _e4_step w )
    : ( Vec i ) per ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 { ( vec_push [i] per * 16 step ) = k + k 1 }
    ( vec_push [i] per * 4 step ) ( vec_push [i] per * 4 step )
    : i units + h * 2 E4_MARGIN
    : i size * units * 72 step
    : ( Vec u ) a ?? ( front_pool_take [u] . pools samples size ) { T x → x F → ( vec_zeroed [u] size ) }
    ^ ( front_new_in [u] . pools samples a units per )
}

@ _e4_kept_motion E4Pools pools i w i h → ( FrontWriter i32 ) {
    : ( Vec i ) per ( vec_new [i] )
    ( vec_push [i] per * H4_MOTION w )
    : i size * * w h H4_MOTION
    : ( Vec i32 ) a ?? ( front_pool_take [i32] . pools motion size ) { T x → x F → ( vec_zeroed [i32] size ) }
    ^ ( front_new_in [i32] . pools motion a h per )
}

// Of a picture that nothing refers to.
@ _e4_no_samples → ( FrontWriter u ) { ^ ( front_new [u] ( vec_new [u] ) 0 ( vec_new [i] ) ) }

@ _e4_no_motion → ( FrontWriter i32 ) { ^ ( front_new [i32] ( vec_new [i32] ) 0 ( vec_new [i] ) ) }

@ _e4_look ( FrontView u ) v i w i uid → E4Look {
    : i step ( _e4_step w )
    ^ @ E4Look {
        ( front_lane [u] v 0 ) ( front_lane [u] v 1 ) ( front_lane [u] v 2 ) ( front_lane [u] v 3 ) ( front_lane [u] v 4 ) ( front_lane [u] v 5 )
        step / step 2 + * * 16 E4_MARGIN step E4_PAD uid
    }
}

// ── Waiting ─────────────────────────────────────────────────────────

// Until so many units of `f` are there. A thread that has to sleep for them
// gives its turn to another one meanwhile (enc_crew.nu).
@ _e4_wait [A] ( Front A ) f i units Semaphore turn → v {
    ? >= ( front_ready [A] f ) units { ^ } {}
    ( sem_release turn )
    : b _there ( front_wait [A] f units )
    ( sem_acquire turn )
}

// ── Making it ───────────────────────────────────────────────────────

// Room for the rows a filter needs.
: E4Rows {
    ( Vec u ) lines  // 16 rows of samples and the five around them, wider than the picture by __EK_SIDE
    ( Vec i16 ) sums  // one row, filtered down and not rounded
}

: i __EK_SIDE 8

@ _e4_rows_room i w → E4Rows { ^ @ E4Rows { ( vec_zeroed [u] * 21 + ( _e4_step w ) * 2 __EK_SIDE ) ( vec_zeroed [i16] + ( _e4_step w ) * 2 __EK_SIDE ) } }

// A row of `n` samples at `at`, gone on with for `pad` at both ends.
@ __ek_widen ( Slice u ) s i at i n ( Slice u ) d i to i pad → v {
    : ( Slice u ) o ( slice_window [u] d to + n * 2 pad )
    : u first ( slice_at [u] s at )
    : u last ( slice_at [u] s - + at n 1 )
    : ~ i k 0
    ~ < k pad { ( slice_put [u] o k first ) ( slice_put [u] o + + pad n k last ) = k + k 1 }
    : i _n ( slice_copy [u] ( slice_window [u] o pad n ) ( slice_window [u] s at n ) )
}

// The three half pictures of one row: `r` is the row's place in `lines`,
// `wide` the distance between those.
simd @ __ek_halves ( Slice u ) lines i r i wide ( Slice i16 ) sums ( Slice u ) right ( Slice u ) down ( Slice u ) both i at i step → v {
    : ( Slice u ) a ( slice_window [u] lines - r * 2 wide wide )
    : ( Slice u ) c ( slice_window [u] lines - r wide wide )
    : ( Slice u ) d ( slice_window [u] lines r wide )
    : ( Slice u ) e ( slice_window [u] lines + r wide wide )
    : ( Slice u ) f ( slice_window [u] lines + r * 2 wide wide )
    : ( Slice u ) g ( slice_window [u] lines + r * 3 wide wide )
    : ( Slice u ) h ( slice_window [u] right at step )
    : ( Slice u ) v ( slice_window [u] down at step )
    : ( Slice u ) b ( slice_window [u] both at step )
    : ~ i x 0
    ~ < x wide {
        : v128 sum ( _h4_six ( _h4_wide ( slice_v128_low8 a x ) ) ( _h4_wide ( slice_v128_low8 c x ) ) ( _h4_wide ( slice_v128_low8 d x ) )
        ( _h4_wide ( slice_v128_low8 e x ) ) ( _h4_wide ( slice_v128_low8 f x ) ) ( _h4_wide ( slice_v128_low8 g x ) ) )
        ( slice_put_v128_i16 sums x sum )
        ? & >= x __EK_SIDE < x + step __EK_SIDE { ( slice_put_v128_low8 v - x __EK_SIDE ( _h4_round sum ) ) } {}
        = x + x 8
    }
    = x 0
    ~ < x step {
        : i o + x __EK_SIDE
        ( slice_put_v128_low8 h x ( _h4_round ( _h4_six
        ( _h4_wide ( slice_v128_low8 d - o 2 ) ) ( _h4_wide ( slice_v128_low8 d - o 1 ) ) ( _h4_wide ( slice_v128_low8 d o ) )
        ( _h4_wide ( slice_v128_low8 d + o 1 ) ) ( _h4_wide ( slice_v128_low8 d + o 2 ) ) ( _h4_wide ( slice_v128_low8 d + o 3 ) ) ) ) )
        ( slice_put_v128_low8 b x ( _h4_both
        ( slice_v128_i16 sums - o 2 ) ( slice_v128_i16 sums - o 1 ) ( slice_v128_i16 sums o )
        ( slice_v128_i16 sums + o 1 ) ( slice_v128_i16 sums + o 2 ) ( slice_v128_i16 sums + o 3 ) ) )
        = x + x 8
    }
}

inline @ __ek_hold i v i most → i { ^ ? < v 0 0 ? > v most most v }

// Row `unit` of macroblocks, counted from the first margin, out of the
// picture `y`, `cb`, `cr` of w × h macroblocks; to the first row `out` has
// not handed out plus `ahead`.
@ _e4_keep_row ( Slice u ) y ( Slice u ) cb ( Slice u ) cr i w i h i unit i ahead E4Rows room ( FrontWriter u ) out → v {
    : i step ( _e4_step w )
    : i wide + step * 2 __EK_SIDE
    : i first * 16 - unit E4_MARGIN
    : ( Slice u ) lines ( slice_from_vec [u] . room lines )
    : ( Slice i16 ) sums ( slice_from_vec [i16] . room sums )
    : ~ i r 0
    ~ < r 21 {
        ( __ek_widen y * * 16 w ( __ek_hold + first - r 2 - * 16 h 1 ) * 16 w lines * r wide + E4_PAD __EK_SIDE )
        = r + r 1
    }
    : ( Slice u ) full ( front_rest [u] out 0 )
    : ( Slice u ) right ( front_rest [u] out 1 )
    : ( Slice u ) down ( front_rest [u] out 2 )
    : ( Slice u ) both ( front_rest [u] out 3 )
    = r 0
    ~ < r 16 {
        : i at * + * 16 ahead r step
        : i from * + r 2 wide
        : i _n ( slice_copy [u] ( slice_window [u] full at step ) ( slice_window [u] lines + from __EK_SIDE step ) )
        ( __ek_halves lines from wide sums right down both at step )
        = r + r 1
    }
    : ( Slice u ) b ( front_rest [u] out 4 )
    : ( Slice u ) c ( front_rest [u] out 5 )
    = r 0
    ~ < r 8 {
        : i from * * 8 w ( __ek_hold + / first 2 r - * 8 h 1 )
        : i to * + * 8 ahead r / step 2
        ( __ek_widen cb from * 8 w b to / E4_PAD 2 )
        ( __ek_widen cr from * 8 w c to / E4_PAD 2 )
        = r + r 1
    }
}
