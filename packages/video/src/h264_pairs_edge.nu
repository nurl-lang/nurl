// packages/video/src/h264_pairs_edge.nu — deblocking a frame whose
// macroblocks come in pairs (ITU-T H.264, 8.7).
//
// Within a macroblock, and between two of the same kind, an edge is what it
// is in any picture; a field's macroblock only takes every second row. Where
// a field's meets a frame's, a row of the one lies beside a row of either
// half of the other, so the lanes of one edge go by two macroblocks, and no
// two vectors can be compared.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_edge.nu`
$ `h264_state.nu`
$ `h264_deblock.nu`

inline @ __hf_is_field inout H4Look k i addr → b { ^ != 0 & # i ( slice_at [i32] . . k m kind addr ) H4_FIELD }

// Lanes, all ones where a bit of the 16 is set.
@ __hf_lanes i bits → v128 {
    : v128 one ( nurl_v128_set64 0x8040201008040201 0x8040201008040201 )
    : v128 x ( nurl_v128_unpacklo64 ( nurl_v128_bcast8 & bits 255 ) ( nurl_v128_bcast8 & >> bits 8 255 ) )
    ^ ( nurl_v128_eq8 ( nurl_v128_and x one ) one )
}

// Which rows of samples have coefficients beside the edge: of `bits`, a
// macroblock's blocks, those in column `x`, the first row of samples being
// in row `from` of blocks and each block `tall` rows.
@ __hf_rows i bits i x i from i tall → i {
    : ~ i out 0
    : ~ i j 0
    ~ < * j tall 16 {
        ? != 0 & bits << 1 + x * 4 & + from j 3 { = out | out << - << 1 tall 1 * j tall } {}
        = j + j 1
    }
    ^ out
}

// The left edge of macroblock `m`, number `low` of its pair, where the pair
// to the left is of the other kind: `other` is its upper macroblock.
simd @ __hf_left_mixed inout H4Look k H4Edges e H4Here m i low b field i other → v {
    : i own ( __hf_rows . m coded 0 0 4 )
    : ~ i t 0
    ~ < t 2 {
        // a field's rows are beside the two of a frame in turn, a frame's
        // beside the one field and the other
        : i there + other * t . k w
        : i rows ? field ? == t 0 255 65280 ? == t 0 21845 43690
        : i theirs # i ( slice_at [i32] . . k m coded there )
        : i coded & rows | own ? field << ( __hf_rows & theirs 65535 3 0 2 ) * 8 t ( __hf_rows theirs 3 * 2 low 8 )
        : b strong != 0 & | . m kind # i ( slice_at [i32] . . k m kind there ) H4_INTRA
        ( _h4_between k e . m slice . m qp # i ( slice_at [u] . . k m qp there ) )
        ? . k luma {
            : v128 limit ( _h4_reach ( __hf_lanes coded ) ( nurl_v128_bcast8 255 ) . . k y one . . k y two )
            ( _h4_edge_luma . . k r y . m at_y . k step T @ H4Bounds { . . k y alpha . . k y beta limit ( __hf_lanes rows ) } strong )
        } {}
        ? . k chroma {
            // a row of chroma goes by the first of its two rows of luma, in
            // the same field
            : ~ i on 0
            : ~ i two 0
            : ~ i r 0
            ~ < r 8 {
                : i from ? field * 2 r + * 4 >> r 1 & r 1
                = on | on << & >> rows from 1 r
                = two | two << & >> coded from 1 r
                = r + r 1
            }
            : v128 limit ( _h4_reach ( __hf_lanes | two << two 8 ) ( nurl_v128_bcast8 255 ) . . k c one . . k c two )
            ( _h4_edge_chroma . . k r cb . . k r cr . m at_c . k half T @ H4Bounds {
                . . k c alpha . . k c beta limit ( nurl_v128_and . k planes ( __hf_lanes | on << on 8 ) )
            } strong )
        } {}
        = t + t 1
    }
}

// The upper edge, at (at_y, at_c), where macroblock `other` above it is of
// the other kind.
@ __hf_above_mixed inout H4Look k H4Edges e H4Here m i other i at_y i at_c → v {
    ( _h4_between k e . m slice . m qp # i ( slice_at [u] . . k m qp other ) )
    ? != 0 & | . m kind # i ( slice_at [i32] . . k m kind other ) H4_INTRA { ( _h4_edge k F 0 at_y at_c 3 ( _h4_no_lanes ) ) ^ } {}
    : i bits & | . m coded >> # i ( slice_at [i32] . . k m coded other ) 12 15
    ( _h4_edge k F 0 at_y at_c 0 @ H4Lanes { ( _h4_lanes_of bits 0 1 ) ( nurl_v128_bcast8 255 ) } )
}

// Take the rows from now on as a field's or as the frame's.
inline @ __hf_as inout H4Look k b field → v {
    = . k field field
    = . k most ( _h4_apart field )
    = . k step * ? field 32 16 . k w
    = . k half * ? field 16 8 . k w
}

@ __hf_words inout H4Look k i row i x → ( Slice i32 ) { ^ ( _h4_words_of . . k r motion * H4_MOTION + * - row . . k r first . k w x ) }

// Macroblock `low` of the pair in column `x` whose upper row is `y`.
@ __hf_block inout H4Look k H4Edges e i slice i x i y i low b field → v {
    : i w . k w
    : i row + y low
    : i addr + * row w x
    : i up - y 2
    ( __hf_as k F )
    : i line . k step
    : i line_c . k half
    : i down - y . . k r first
    : i at_y + * * down 16 line + * 16 x * low ? field line * 16 line
    : i at_c + * * down 8 line_c + * 8 x * low ? field line_c * 8 line_c
    ( __hf_as k field )
    : H4Here m ( _h4_here k slice addr ( __hf_words k row x ) at_y at_c )
    ? > x 0 {
        : i left - + * y w x 1
        ? ( _h4_open k e addr left ) {
            ? != field ( __hf_is_field k left ) { ( __hf_left_mixed k e m low field left ) } {
                ( _h4_edge_beside k e m - addr 1 ( __hf_words k row - x 1 ) T 4 )
            }
        } {}
    } {}
    ( _h4_edges_inside k e m T )
    ? & == low 1 ! field {
        ( _h4_edge_beside k e m - addr w ( __hf_words k - row 1 x ) F 4 )
    } {
        ? >= up 0 {
            : i above + * up w x
            ? ( _h4_open k e addr above ) {
                : b other ( __hf_is_field k above )
                ? == field other {
                    : i by ? field + up low + up 1
                    ( _h4_edge_beside k e m + * by w x ( __hf_words k by x ) F ? field 3 4 )
                } {
                    ? field { ( __hf_above_mixed k e m + above w at_y at_c ) } {
                        // the frame's rows meet the two fields one by one
                        ( __hf_as k T )
                        ( __hf_above_mixed k e m above at_y at_c )
                        ( __hf_above_mixed k e m + above w + at_y line + at_c line_c )
                        ( __hf_as k F )
                    }
                }
            } {}
        } {}
    }
    ( _h4_edges_inside k e m F )
}

// Filter the row of pairs whose upper macroblocks are row `y`.
@ _h4_deblock_pairs H4Mbs m ( Vec H4Edges ) slices ( Vec i ) tables ( Vec i ) chroma_qps H4Rows r i y b grey → v {
    : i w . m w
    : ~ H4Look k ( _h4_look m tables chroma_qps r grey F )
    : ~ i x 0
    ~ < x w {
        : i addr + * y w x
        : i slice # i ( vec_at [i32] . m slice addr )
        ? >= slice 0 {
            : H4Edges e ( vec_at [H4Edges] slices slice )
            ? != . e off 1 {
                : b field ( __hf_is_field k addr )
                ( __hf_block k e slice x y 0 field )
                ( __hf_block k e slice x y 1 field )
            } {}
        } {}
        = x + x 1
    }
}
