// packages/video/src/enc_guess.nu — the prediction of a whole macroblock
// from other pictures, as its motion says.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`
$ `h264_motion.nu`
$ `h264_inter.nu`
$ `h264_mb.nu`
$ `enc_cost.nu`
$ `enc_state.nu`
$ `enc_motion.nu`

// Weigh the prediction of block `o` from the first list's first picture.
@ _e4_weigh_first inout E4Scene sc E4Block o ( Slice u ) d b chroma → v {
    : E4Weight t . sc weight
    : i32 shift # i32 . t shift
    ( _h4_weigh d + * 16 . o y . o x 16 . o w . o h # i32 . t luma shift # i32 . t luma_add )
    ? ! chroma { ^ } {}
    : i at + * 16 / . o y 2 / . o x 2
    ( _h4_weigh d + 256 at 16 / . o w 2 / . o h 2 # i32 . t cb shift # i32 . t cb_add )
    ( _h4_weigh d + 264 at 16 / . o w 2 / . o h 2 # i32 . t cr shift # i32 . t cr_add )
}

// The mean of the predictions `d` and `two` in `d`, or what their pictures'
// distances in time make of it.
@ _e4_join inout E4Scene sc E4Block o i ref0 i ref1 ( Slice u ) two ( Slice u ) d b chroma → v {
    : i32 far ( slice_at [i32] . . sc h weights + * 32 ref0 ref1 )
    : i at + * 16 . o y . o x
    : i to + * 16 / . o y 2 / . o x 2
    ? == far # i32 32 {
        ( _e4_mix d at two at 16 d at 16 . o w . o h )
        ? chroma {
            ( _e4_mix d + 256 to two + 256 to 16 d + 256 to 16 / . o w 2 / . o h 2 )
            ( _e4_mix d + 264 to two + 264 to 16 d + 264 to 16 / . o w 2 / . o h 2 )
        } {}
        ^
    } {}
    : i32 near - # i32 64 far
    ( _h4_weigh_two two at 16 d at 16 . o w . o h near far # i32 5 # i32 0 )
    ? chroma {
        ( _h4_weigh_two two + 256 to 16 d + 256 to 16 / . o w 2 / . o h 2 near far # i32 5 # i32 0 )
        ( _h4_weigh_two two + 264 to 16 d + 264 to 16 / . o w 2 / . o h 2 near far # i32 5 # i32 0 )
    } {}
}

// Predict block `o` with the references and vectors given, -1 for a list not
// used, into `guess`.
simd @ _e4_guess_block inout E4Work w inout E4Scene sc E4Block o i ref0 i32 mv0 i ref1 i32 mv1 b chroma → v {
    : ( Slice u ) d ( slice_from_vec [u] . w guess )
    ? >= ref0 0 {
        ( _e4_fetch w ( slice_at [E4Look] . sc looks ref0 ) o mv0 d chroma )
        ? & == ref0 0 . . sc weight on { ( _e4_weigh_first sc o d chroma ) } {}
        ? < ref1 0 { ^ } {}
        : ( Slice u ) two ( slice_from_vec [u] . w other )
        ( _e4_fetch w ( slice_at [E4Look] . sc looks + . . sc h refs0 ref1 ) o mv1 two chroma )
        ( _e4_join sc o ref0 ref1 two d chroma )
        ^
    } {}
    ( _e4_fetch w ( slice_at [E4Look] . sc looks + . . sc h refs0 ref1 ) o mv1 d chroma )
}

// Predict the macroblock into `guess` as the picture's motion has it.
simd @ _e4_predict inout E4Work w inout E4Scene sc i cut → v {
    : ( Slice i32 ) mo ( slice_window [i32] . . . sc h r motion . . w k words H4_MOTION )
    : i n ? == cut 0 1 ? == cut 3 4 2
    : i wide ? >= cut 2 8 16
    : i high ? & 1 cut 8 16
    : ~ i k 0
    ~ < k n {
        : i x ? == cut 1 0 * 8 & k 1
        : i y ? == cut 1 * 8 k * 4 & k 2
        : i q + / x 8 / y 4
        : i block + y / x 4
        : i r0 # i ( slice_at [i32] mo + H4_REFS q )
        : i r1 # i ( slice_at [i32] mo + + H4_REFS 4 q )
        ( _e4_guess_block w sc @ E4Block { x y wide high } ? < r0 0 -1 & r0 31 ( slice_at [i32] mo block ) ? < r1 0 -1 & r1 31 ( slice_at [i32] mo + 16 block ) T )
        = k + k 1
    }
}

// How far `guess` is from the picture in block `o`.
inline @ _e4_guess_cost inout E4Work w inout E4Scene sc E4Block o → i {
    : ( Slice u ) d ( slice_from_vec [u] . w guess )
    : i at + * 16 . o y . o x
    ^ ( _e4_satd . sc y + + . . w k at_y * . o y . . sc h step . o x . . sc h step d at d at 16 . o w . o h )
}

// Whether every vector of the macroblock may be used.
@ _e4_reachable ( Slice i32 ) mo E4Room r → b {
    : ~ i k 0
    ~ < k 32 {
        : i32 mv ( slice_at [i32] mo k )
        : i x ( _h4_mv_x mv )
        : i y ( _h4_mv_y mv )
        ? | | < x * 4 . r left > x * 4 . r right | < y * 4 . r up > y * 4 . r down { ^ F } {}
        = k + k 1
    }
    ^ T
}
