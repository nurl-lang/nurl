// packages/video/src/h264_state.nu — what is remembered of a picture's
// macroblocks while it is decoded.
//
// By address, 16 × 16 samples each, row after row. Blocks inside one are
// numbered row after row too, four to a row, but for the coefficients, which
// come in decoding order: by quarters, and by quarters of those.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// What a macroblock is; more than one may be set.
: i H4_NXN 1  // predicted from its neighbours, 4 × 4 or 8 × 8 at a time
: i H4_I16 2  // …as a whole
: i H4_PCM 4  // its samples as they are
: i H4_INTRA 7
: i H4_SKIP 8  // nothing is said of it
: i H4_DCT8 16
: i H4_DIRECT 32  // its motion follows from others'
: i H4_WHOLE 64  // it moves as one
: i H4_QUARTERS 128  // none of its quarters moves in parts
// quarter q follows from others'
: i H4_DIRECT8 256  // << q
: i H4_FIELD 4096  // in a frame of pairs: every second row of its pair

// How a macroblock moves, for the pictures that come after it as well: 40
// words. Its sixteen blocks' vectors for each of the two lists, x in the low
// half and y in the high one, 0 where a list is not used; then what each
// quarter refers to in each list: the picture's number times 32, plus its
// place in the list, or -1.
: i H4_MOTION 40
: i H4_REFS 32

: H4Mbs {
    i w
    i h  // so many rows at most
    i tall  // rows of macroblocks decoded together, at most: 2 for pairs
    ( Vec i32 ) slice  // the slice it belongs to, -1 before it is decoded
    ( Vec i32 ) kind
    ( Vec u ) qp
    ( Vec i32 ) cbp  // coded_block_pattern; from bit 8 on, which DC blocks (Y, Cb, Cr) have coefficients
    ( Vec i32 ) coded  // a bit for each of its sixteen blocks that has coefficients
    ( Vec u ) chroma_mode
    // Of the row at hand, in the second half, and the one above it, in the
    // first (or rows of pairs): nothing asks for them later, and a whole
    // picture of them would go through the caches for nothing.
    ( Vec u ) count  // 24 a macroblock: coefficients of each block, Y, then Cb and Cr
    ( Vec u ) mode  // 16 a macroblock: directions of intra prediction
    ( Vec u ) mvd  // 64 a macroblock: sizes of the vector differences, x and y, both lists
}

// The same as views, for the length of a row.
: H4Seen {
    ( Slice i32 ) slice
    ( Slice i32 ) kind
    ( Slice u ) qp
    ( Slice i32 ) cbp
    ( Slice i32 ) coded
    ( Slice u ) chroma_mode
    ( Slice u ) count
    ( Slice u ) mode
    ( Slice u ) mvd
}

@ _h4_seen H4Mbs m → H4Seen {
    ^ @ H4Seen {
        ( slice_from_vec [i32] . m slice ) ( slice_from_vec [i32] . m kind ) ( slice_from_vec [u] . m qp )
        ( slice_from_vec [i32] . m cbp ) ( slice_from_vec [i32] . m coded ) ( slice_from_vec [u] . m chroma_mode )
        ( slice_from_vec [u] . m count ) ( slice_from_vec [u] . m mode ) ( slice_from_vec [u] . m mvd )
    }
}

@ __hs_minus i n → ( Vec i32 ) {
    : ( Vec i32 ) v ( vec_with_cap [i32] n )
    ~ < ( vec_len [i32] v ) n { ( vec_push [i32] v # i32 -1 ) }
    ^ v
}

@ _h4_mbs i w i h i tall → H4Mbs {
    : i n * w h
    : i side * w tall
    ^ @ H4Mbs {
        w h tall ( __hs_minus n ) ( vec_zeroed [i32] n ) ( vec_zeroed [u] n ) ( vec_zeroed [i32] n ) ( vec_zeroed [i32] n )
        ( vec_zeroed [u] n ) ( vec_zeroed [u] * 48 side ) ( vec_zeroed [u] * 32 side ) ( vec_zeroed [u] * 128 side )
    }
}

// The row at hand is done and becomes the one above; `tall` as above, of this
// picture.
@ _h4_mbs_next_row H4Mbs m i tall → v {
    : i w * . m w tall
    ( slice_move [u] ( slice_from_vec [u] . m count ) * 24 w 0 * 24 w )
    ( slice_move [u] ( slice_from_vec [u] . m mode ) * 16 w 0 * 16 w )
    ( slice_move [u] ( slice_from_vec [u] . m mvd ) * 64 w 0 * 64 w )
}

// Ready for the next picture: none of it is decoded.
@ _h4_mbs_clear H4Mbs m → v {
    : ( Slice i32 ) s ( slice_from_vec [i32] . m slice )
    : ~ i k 0
    ~ < k ( slice_len [i32] s ) { ( slice_put [i32] s k # i32 -1 ) = k + k 1 }
}

// ── Vectors ─────────────────────────────────────────────────────────

inline @ _h4_mv_x i32 mv → i { ^ # i >> << mv 16 16 }

inline @ _h4_mv_y i32 mv → i { ^ # i >> mv 16 }

inline @ _h4_mv i x i y → i32 { ^ # i32 | & x 65535 << & y 65535 16 }
