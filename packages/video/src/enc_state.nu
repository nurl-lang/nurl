// packages/video/src/enc_state.nu — what a macroblock is encoded with.
//
// The decoder's memory of its neighbours, its predictions and its transforms
// are used as they are (H4Work, H4Scene): what the encoder takes a stream to
// decode to is worked out by the code that decodes it. Beside them stand the
// picture to be coded, the pictures it may refer to, and room for trying
// things.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_motion.nu`
$ `h264_mb.nu`
$ `enc_pen.nu`
$ `enc_dct.nu`
$ `enc_trellis.nu`
$ `enc_sets.nu`

// What never changes, made once an encoder.
: E4Tables {
    H4Tables h
    ( Vec i32 ) scales  // _h4_scales, all weights 16
    ( Vec i32 ) factors4  // _e4_factors
    ( Vec i32 ) factors8
    ( Vec f ) worths4
    ( Vec f ) worths8
    ( Vec i32 ) price
    ( Vec i32 ) reach  // what a component of a vector takes by its distance from the guess, in parts of a bit
}

: i E4_REACH 4096

// By and large what _e4_mvd writes.
@ __ew_reach → ( Vec i32 ) {
    : ( Vec i32 ) out ( vec_with_cap [i32] E4_REACH )
    ( vec_push [i32] out # i32 128 )
    : ~ i d 1
    ~ < d E4_REACH {
        ( vec_push [i32] out # i32 # i * # f E4_BIT + 1.7 * 1.9 / ( log # f + d 1 ) ( log 2.0 ) )
        = d + d 1
    }
    ^ out
}

@ _e4_tables → E4Tables {
    : ( Vec u ) flat ( vec_with_cap [u] 224 )
    ~ < ( vec_len [u] flat ) 224 { ( vec_push [u] flat # u 16 ) }
    ^ @ E4Tables {
        ( _h4_tables ) ( _h4_scales flat ) ( _e4_factors 4 ) ( _e4_factors 8 ) ( _e4_worths 4 ) ( _e4_worths 8 ) ( _e4_prices ) ( __ew_reach )
    }
}

// How far a reference picture goes on past its edges, in samples of luma, and
// how far a vector may point past them.
: i E4_PAD 32

: i E4_BEYOND 28

// A picture to predict from, as views: luma as it is, half a sample to the
// right, half a sample down, and both; then chroma. The picture's first
// sample of luma is at `zero`.
: E4Look {
    ( Slice u ) full
    ( Slice u ) right
    ( Slice u ) down
    ( Slice u ) both
    ( Slice u ) cb
    ( Slice u ) cr
    i step  // from row to row of luma
    i step_c
    i zero
    i uid
}

: E4Scene {
    H4Scene h
    // the picture to be coded, laid out as the decoder's rows
    ( Slice u ) y
    ( Slice u ) y_like  // …its luma in the light of the first list's first picture
    ( Slice u ) cb
    ( Slice u ) cr
    ( Slice i32 ) qps  // the quantiser wanted for each macroblock
    ( Slice i32 ) factors4
    ( Slice i32 ) factors8
    ( Slice f ) worths4
    ( Slice f ) worths8
    ( Slice i32 ) price
    ( Slice i32 ) reach
    ( Slice E4Look ) looks  // the first list's, then the second's
    ( Slice i32 ) hints  // vectors found in the small pictures: for each look a word a macroblock
    E4Weight weight  // of the first list's first picture
    i size  // of the picture in macroblocks
    i below  // rows of luma a vector may point down: further ones may not be there yet
    i tall  // the picture's rows of luma, whole macroblocks
    i effort
}

// How a macroblock is going to be coded. `kind` as the syntax numbers them:
// of a P slice 0 to 3, of a B slice 0 to 22, E4_SKIP, or E4_NXN and E4_I16.
: i E4_SKIP 100

: i E4_NXN 101

: i E4_I16 102

: E4Work {
    H4Work k
    ( Vec i32 ) c  // coefficients, 24 blocks of 16 as in H4Work
    ( Vec i32 ) lev  // their levels, then those of the first ones: 16 of luma, 4 of each chroma plane
    ( Vec u ) guess  // the prediction from other pictures: 16 × 16, then two of 8 × 8, rows 16 apart
    ( Vec u ) other  // the second one of two, laid out the same
    ( Vec i32 ) direct  // how it moves when nothing is said
    ( Vec i32 ) best  // how it moves cut in each of the four ways, then in the best way found
    ( Vec i32 ) found  // vectors: of the whole for each reference, from 64 on of its quarters, and guesses for a search
    ( Vec i ) modes  // the 16 directions of blocks of 4 × 4, then those of 8 × 8 in the same places
    ( Vec u ) states  // contexts for a dry pen
    E4Ways ways
    i kind  // E4_SKIP …
    i parts  // of kind 3 or 22: of each quarter, 4 bits, what it uses: 0 direct, 1 to 3 lists
    i qp  // wanted
    i qp_c  // for chroma
    i last_qp  // of the macroblock coded before
    f lambda  // squared error for a bit
    i price  // sum of differences for a bit, times 256
    b careful  // choose the levels
    i spent  // of the last trial, in parts of a bit
}

// Where the first ones' levels lie in `lev`.
: i E4_DC 384

@ _e4_work → E4Work {
    ^ @ E4Work {
        ( _h4_work ) ( vec_zeroed [i32] 384 ) ( vec_zeroed [i32] 408 ) ( vec_zeroed [u] 512 ) ( vec_zeroed [u] 512 )
        ( vec_zeroed [i32] H4_MOTION ) ( vec_zeroed [i32] 200 ) ( vec_zeroed [i32] 512 ) ( vec_zeroed [i] 32 ) ( vec_zeroed [u] 1024 ) ( _e4_ways )
        0 0 0 0 0 0.0 0 F 0
    }
}

// The exchange between squared error and bits at a quantiser.
@ _e4_lambda i qp → f { ^ * 0.85 ( pow 2.0 / # f - qp 12 3.0 ) }
