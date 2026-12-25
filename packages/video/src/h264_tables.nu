// packages/video/src/h264_tables.nu — tables every part of the decoder reads,
// made once.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_sets.nu`
$ `h264_cavlc.nu`
$ `h264_cabac.nu`
$ `h264_deblock.nu`

// What never changes, made once a decoder.
: H4Tables {
    H4Vlc vlc
    ( Vec u ) cabac
    ( Vec i ) starts  // of the contexts
    ( Vec i ) places8  // contexts of an 8 × 8 block's places
    // where the k-th coefficient of a block goes, in columns; from 16 on the
    // same in rows, for the block of first coefficients; from 32 on for a
    // block without its first; from 47 on for four first ones of chroma
    ( Vec i ) scan4
    // …of an 8 × 8 block; from 64 on the four parts variable-length codes cut
    // it into
    ( Vec i ) scan8
    // the three of a field's blocks, whose rows lie twice as far apart
    ( Vec i ) field_places8
    ( Vec i ) field_scan4
    ( Vec i ) field_scan8
    ( Vec i ) edges
    ( Vec i ) chroma_qps
    ( Vec i32 ) plain  // factors that change nothing, for first coefficients
    ( Vec i ) cbps  // coded_block_pattern by code: 48 intra, 48 inter, and the 16 of each without chroma
}

// scan4 as said above, for the order `z4` of a block's places, in rows.
@ __ht_scan4 ( Vec i ) z4 → ( Vec i ) {
    : ( Vec i ) scan4 ( vec_new [i] )
    ~ p z4 { ( vec_push [i] scan4 + * 4 & p 3 >> p 2 ) }
    ( vec_extend [i] scan4 z4 )
    : ~ i k 1
    ~ < k 16 { ( vec_push [i] scan4 ( vec_at [i] scan4 k ) ) = k + k 1 }
    ( vec_push [i] scan4 0 ) ( vec_push [i] scan4 1 ) ( vec_push [i] scan4 2 ) ( vec_push [i] scan4 3 )
    ^ scan4
}

@ __ht_scan8 ( Vec i ) z8 → ( Vec i ) {
    : ( Vec i ) scan8 ( vec_new [i] )
    ~ p z8 { ( vec_push [i] scan8 + * 8 & p 7 >> p 3 ) }
    : ~ i k 0
    ~ < k 64 { ( vec_push [i] scan8 ( vec_at [i] scan8 + * 4 & k 15 >> k 4 ) ) = k + k 1 }
    ^ scan8
}

// The field scans of tables 8-13 and 8-14, in rows.
@ __ht_field4 → ( Vec i ) { ^ ( _h4_ints 16 [i | 0 4 1 8 12 5 9 13 2 6 10 14 3 7 11 15] ) }

@ __ht_field8 → ( Vec i ) {
    ^ ( _h4_ints 64 [i |
    0 8 16 1 9 24 32 17 2 25 40 48 56 33 10 3 18 41 49 57 26 11 4 19 34 42 50 58 27 12 5 20
    35 43 51 59 28 13 6 21 36 44 52 60 29 14 22 37 45 53 61 30 7 15 38 46 54 62 23 31 39 47 55 63] )
}

@ _h4_tables → H4Tables {
    : ( Vec i32 ) plain ( vec_with_cap [i32] 64 )
    ~ < ( vec_len [i32] plain ) 64 { ( vec_push [i32] plain # i32 16 ) }
    ^ @ H4Tables {
        ( _h4_vlc ) ( _h4_cabac_tables ) ( _h4_cabac_starts ) ( _h4_places8 F )
        ( __ht_scan4 ( _h4_zigzag4 ) ) ( __ht_scan8 ( _h4_zigzag8 ) )
        ( _h4_places8 T ) ( __ht_scan4 ( __ht_field4 ) ) ( __ht_scan8 ( __ht_field8 ) )
        ( _h4_edge_tables ) ( _h4_chroma_qps ) plain
        // Table 9-4
        ( _h4_ints 128 [i |
        47 31 15 0 23 27 29 30 7 11 13 14 39 43 45 46 16 3 5 10 12 19 21 26 28 35 37 42 44 1 2 4 8 17 18 20 24 6 9 22 25 32 33 34 36 40 38 41
        0 16 1 2 4 8 32 3 5 10 12 15 47 7 11 13 14 6 9 31 35 37 42 44 33 34 36 40 39 43 45 46 17 18 20 24 19 21 26 28 23 27 29 30 22 25 38 41
        15 0 7 11 13 14 3 5 10 12 1 2 4 8 6 9
        0 1 2 4 8 3 5 10 12 15 7 11 13 14 6 9] )
    }
}

// The scaling of a picture parameter set, by quantiser: six lists of 52
// times 16 factors, then two of 52 times 64, in columns as the coefficients
// are (8.5.9). A product is still to be rounded off by 4 bits, or by 6 in an
// 8 × 8 block.
@ _h4_scales ( Vec u ) lists → ( Vec i32 ) {
    : ( Vec i ) v4 ( _h4_ints 18 [i | 10 16 13 11 18 14 13 20 16 14 23 18 16 25 20 18 29 23] )
    : ( Vec i ) v8 ( _h4_ints 36 [i | 20 18 32 19 25 24 22 19 35 21 28 26 26 23 42 24 33 31 28 25 45 26 35 33 32 28 51 30 40 38 36 32 58 34 46 43] )
    : ( Vec i32 ) out ( vec_with_cap [i32] 11648 )
    : ~ i list 0
    ~ < list 8 {
        : b small < list 6
        : i side ? small 4 8
        : i from ? small * list 16 + 96 * - list 6 64
        : ~ i qp 0
        ~ < qp 52 {
            : i six % qp 6
            : ~ i k 0
            ~ < k * side side {
                : i x / k side
                : i y % k side
                : ~ i norm 0
                ? small {
                    = norm ( vec_at [i] v4 + * six 3 ? == 0 & | x y 1 0 ? == 1 & & x y 1 1 2 )
                } {
                    : i xs & x 3
                    : i ys & y 3
                    // both on a multiple of 4, both odd, both on 2 past one …
                    : i class ? & == xs 0 == ys 0 0 ? == 1 & & xs ys 1 1 ? & == xs 2 == ys 2 2 ? | & == xs 0 == 1 & ys 1 & == ys 0 == 1 & xs 1 3 ? | & == xs 0 == ys 2 & == xs 2 == ys 0 4 5
                    = norm ( vec_at [i] v8 + * six 6 class )
                }
                : i weight # i ( vec_at [u] lists + from + * y side x )
                ( vec_push [i32] out # i32 << * weight norm / qp 6 )
                = k + k 1
            }
            = qp + qp 1
        }
        = list + list 1
    }
    ^ out
}

@ _h4_scale4 ( Slice i32 ) scales i list i qp → ( Slice i32 ) { ^ ( slice_window [i32] scales + * list 832 * qp 16 16 ) }

@ _h4_scale8 ( Slice i32 ) scales i list i qp → ( Slice i32 ) { ^ ( slice_window [i32] scales + + 4992 * list 3328 * qp 64 64 ) }
