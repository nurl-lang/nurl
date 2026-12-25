// packages/video/src/h264_deblock.nu — the filter over block edges
// (ITU-T H.264, 8.7).
//
// Runs a row of macroblocks at a time, one row behind the decoding: what is
// predicted from its neighbours needs them unfiltered, and what later
// pictures refer to is filtered.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_sets.nu`
$ `h264_state.nu`
$ `h264_edge.nu`

// How a slice wants its edges filtered.
: H4Edges { i off i alpha i beta i cb_offset i cr_offset }

// Tables 8-16 and 8-17: 52 alphas, 52 betas, then 52 limits for each strength
// from 1 to 3.
@ _h4_edge_tables → ( Vec i ) {
    ^ ( _h4_ints 260 [i |
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 4 4 5 6 7 8 9 10 12 13
    15 17 20 22 25 28 32 36 40 45 50 56 63 71 80 90 101 113 127 144 162 182 203 226 255 255
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 2 2 2 3 3 3 3 4 4 4
    6 6 7 7 8 8 9 9 10 10 11 11 12 12 13 13 14 14 15 15 16 16 17 17 18 18
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 1 1
    1 1 1 1 1 1 1 2 2 2 2 3 3 3 4 4 4 5 6 6 7 8 9 10 11 13
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 1 1 1 1
    1 1 1 1 1 2 2 2 2 3 3 3 4 4 5 5 6 7 8 8 10 11 12 13 15 17
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 1 1 1 1 1 1 1 1
    1 2 2 2 2 3 3 3 4 4 4 5 6 6 7 8 9 10 11 13 14 16 18 20 23 25] )
}

// Table 8-15: the chroma quantiser for a luma one.
@ _h4_chroma_qps → ( Vec i ) {
    ^ ( _h4_ints 52 [i |
    0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29
    29 30 31 32 32 33 34 34 35 35 36 36 37 37 37 38 38 38 39 39 39 39] )
}

inline @ _h4_chroma_qp ( Slice i ) table i qp i offset → i {
    : i q + qp offset
    ^ ( slice_at [i] table ? < q 0 0 ? > q 51 51 q )
}

// The three planes of the rows at hand and how their blocks moved. Row 0 of
// each is macroblock row `first`.
: H4Rows {
    ( Slice u ) y
    ( Slice u ) cb
    ( Slice u ) cr
    ( Slice i32 ) motion
    i first
}

// ── How strong ──────────────────────────────────────────────────────

// Four blocks along an edge: the vector and the picture of each, from either
// list.
: H4Line { v128 mv0 v128 mv1 v128 ref0 v128 ref1 }

// A macroblock's words, as a window that knows its length: one check for
// all that is read of them.
inline @ __hd_words ( Slice i32 ) motion i at → ( Slice i32 ) { ^ ( slice_window [i32] motion at H4_MOTION ) }

// The row `y` of blocks. (A word of a reference has its place in the list in
// the low 5 bits.)
inline @ __hd_row ( Slice i32 ) mo i y → H4Line {
    : v128 a ( nurl_v128_sra32 ( slice_v128_i32 mo H4_REFS ) 5 )
    : v128 b ( nurl_v128_sra32 ( slice_v128_i32 mo + H4_REFS 4 ) 5 )
    ^ @ H4Line {
        ( slice_v128_i32 mo * 4 y )
        ( slice_v128_i32 mo + 16 * 4 y )
        ? < y 2 ( nurl_v128_unpacklo32 a a ) ( nurl_v128_unpackhi32 a a )
        ? < y 2 ( nurl_v128_unpacklo32 b b ) ( nurl_v128_unpackhi32 b b )
    }
}

inline @ __hd_down ( Slice i32 ) mo i at i step → v128 {
    ^ ( nurl_v128_set32 # i ( slice_at [i32] mo at ) # i ( slice_at [i32] mo + at step ) # i ( slice_at [i32] mo + at * 2 step ) # i ( slice_at [i32] mo + at * 3 step ) )
}

// The column `x`.
inline @ __hd_column ( Slice i32 ) mo i x → H4Line {
    : i up + H4_REFS >> x 1
    : i r0 >> # i ( slice_at [i32] mo up ) 5
    : i r1 >> # i ( slice_at [i32] mo + up 2 ) 5
    : i r2 >> # i ( slice_at [i32] mo + up 4 ) 5
    : i r3 >> # i ( slice_at [i32] mo + up 6 ) 5
    ^ @ H4Line { ( __hd_down mo x 4 ) ( __hd_down mo + 16 x 4 ) ( nurl_v128_set32 r0 r0 r1 r1 ) ( nurl_v128_set32 r2 r2 r3 r3 ) }
}

// Whether two rows, or two columns, of blocks moved differently: number
// `there` of one macroblock and number `here` of another.
inline @ __hd_across ( Slice i32 ) p i there ( Slice i32 ) q i here b upright → v128 {
    ^ ? upright ( __hd_moved ( __hd_column p there ) ( __hd_column q here ) ) ( __hd_moved ( __hd_row p there ) ( __hd_row q here ) )
}

// Lanes where two vectors are a whole sample or more apart either way.
inline @ __hd_apart v128 a v128 b → v128 {
    : v128 far ( nurl_v128_gt16 ( nurl_v128_sub16 ( nurl_v128_max16 a b ) ( nurl_v128_min16 a b ) ) ( nurl_v128_bcast16 3 ) )
    ^ ( nurl_v128_andnot ( nurl_v128_eq32 far ( nurl_v128_zero ) ) ( nurl_v128_bcast8 255 ) )
}

// Lanes where the blocks on the two sides were predicted from different
// places. One pair of pictures may stand in either order, and where it is
// one picture twice either pairing of the vectors will do.
inline @ __hd_moved H4Line p H4Line q → v128 {
    // most move exactly alike
    : v128 differ ( nurl_v128_or ( nurl_v128_or ( nurl_v128_xor . p mv0 . q mv0 ) ( nurl_v128_xor . p mv1 . q mv1 ) ) ( nurl_v128_or ( nurl_v128_xor . p ref0 . q ref0 ) ( nurl_v128_xor . p ref1 . q ref1 ) ) )
    ? == 65535 ( nurl_v128_eqmask8 differ ( nurl_v128_zero ) ) { ^ ( nurl_v128_zero ) } {}
    : v128 same ( nurl_v128_and ( nurl_v128_eq32 . p ref0 . q ref0 ) ( nurl_v128_eq32 . p ref1 . q ref1 ) )
    : v128 cross ( nurl_v128_and ( nurl_v128_eq32 . p ref0 . q ref1 ) ( nurl_v128_eq32 . p ref1 . q ref0 ) )
    : v128 straight ( nurl_v128_andnot ( nurl_v128_or ( __hd_apart . p mv0 . q mv0 ) ( __hd_apart . p mv1 . q mv1 ) ) same )
    : v128 turned ( nurl_v128_andnot ( nurl_v128_or ( __hd_apart . p mv0 . q mv1 ) ( __hd_apart . p mv1 . q mv0 ) ) cross )
    ^ ( nurl_v128_andnot ( nurl_v128_or straight turned ) ( nurl_v128_bcast8 255 ) )
}

// Whether two macroblocks that move as one do so alike.
inline @ __hd_same ( Slice i32 ) p ( Slice i32 ) q → b {
    : i32 a ^^ ( slice_at [i32] p 0 ) ( slice_at [i32] q 0 )
    : i32 b ^^ ( slice_at [i32] p 16 ) ( slice_at [i32] q 16 )
    : i32 c >> ^^ ( slice_at [i32] p H4_REFS ) ( slice_at [i32] q H4_REFS ) 5
    : i32 d >> ^^ ( slice_at [i32] p + H4_REFS 4 ) ( slice_at [i32] q + H4_REFS 4 ) 5
    ^ == # i32 0 | | a b | c d
}

// Lanes whose bit of `bits` is set: the first at `from`, `step` apart.
inline @ __hd_bits i bits i from i step → v128 {
    : v128 one ( nurl_v128_set32 1 << 1 step << 1 * 2 step << 1 * 3 step )
    ^ ( nurl_v128_gt32 ( nurl_v128_and ( nurl_v128_bcast32 & >> bits from 32767 ) one ) ( nurl_v128_zero ) )
}

// ── The edges of a macroblock ───────────────────────────────────────

// The thresholds a quantiser asks for: the two less one, and how far a
// sample may move at strengths 1 to 3. `alpha` below 0: nothing is filtered.
: H4Limits { i alpha i beta i one i two i three }

@ __hd_limits ( Slice i ) tables i qp H4Edges e → H4Limits {
    : i a + qp . e alpha
    : i b + qp . e beta
    : i ia ? < a 0 0 ? > a 51 51 a
    : i ib ? < b 0 0 ? > b 51 51 b
    : i beta ( slice_at [i] tables + 52 ib )
    ^ @ H4Limits {
        ? == beta 0 -1 - ( slice_at [i] tables ia ) 1
        - beta 1
        ( slice_at [i] tables + 104 ia ) ( slice_at [i] tables + 156 ia ) ( slice_at [i] tables + 208 ia )
    }
}

// The lanes of an edge: those with coefficients on either side are of
// strength 2, those that only moved of 1.
: H4Lanes { v128 coded v128 moved }

inline @ __hd_reach v128 coded v128 moved v128 one v128 two → v128 {
    ^ ( nurl_v128_or ( nurl_v128_and coded two ) ( nurl_v128_andnot coded ( nurl_v128_and moved one ) ) )
}

// Those of luma or of the two chroma planes, a half each, in every lane.
: H4Steps { v128 alpha v128 beta v128 one v128 two v128 three }

inline @ __hd_halves i low i high → v128 { ^ ( nurl_v128_unpacklo64 ( nurl_v128_bcast8 low ) ( nurl_v128_bcast8 high ) ) }

inline @ __hd_steps H4Limits a H4Limits b → H4Steps {
    ^ @ H4Steps {
        ( __hd_halves & . a alpha 255 & . b alpha 255 ) ( __hd_halves . a beta . b beta )
        ( __hd_halves . a one . b one ) ( __hd_halves . a two . b two ) ( __hd_halves . a three . b three )
    }
}

// What a row is filtered with. Handed on by its address, like H4Scene.
: H4Look {
    ( Slice i ) tables
    ( Slice i ) chroma_qps
    H4Seen m
    H4Rows r
    i w
    b grey
    i step
    i half
    // for the slice and the two quantisers in `pair`:
    i pair
    b luma  // whether luma is filtered at all
    H4Steps y
    b chroma
    v128 planes  // the lanes of the chroma planes that are
    H4Steps c
}

// See to it that the thresholds are those between two quantisers. They stay
// for the next edge, which mostly wants the same.
@ __hd_between inout H4Look k H4Edges e i slice i qp i other → v {
    : i pair | << slice 16 | << qp 8 other
    ? == pair . k pair { ^ } {}
    = . k pair pair
    : H4Limits y ( __hd_limits . k tables / + + qp other 1 2 e )
    = . k luma >= . y alpha 0
    = . k y ( __hd_steps y y )
    ? . k grey { ^ } {}
    : H4Limits b ( __hd_limits . k tables / + + ( _h4_chroma_qp . k chroma_qps qp . e cb_offset ) ( _h4_chroma_qp . k chroma_qps other . e cb_offset ) 1 2 e )
    : H4Limits c ( __hd_limits . k tables / + + ( _h4_chroma_qp . k chroma_qps qp . e cr_offset ) ( _h4_chroma_qp . k chroma_qps other . e cr_offset ) 1 2 e )
    = . k chroma | >= . b alpha 0 >= . c alpha 0
    = . k planes ( nurl_v128_set64 ? >= . b alpha 0 -1 0 ? >= . c alpha 0 -1 0 )
    = . k c ( __hd_steps b c )
}

// One edge of a macroblock whose first sample is at (at_y, at_c). `kind` 4
// and 3 are edges of intra macroblocks; 0 is one that goes by its lanes.
simd @ __hd_edge inout H4Look k b upright i edge i at_y i at_c i kind H4Lanes l → v {
    : b plain == kind 0
    : v128 on ? plain ( nurl_v128_or . l coded . l moved ) ( nurl_v128_bcast8 255 )
    ? . k luma {
        : v128 limit ? plain ( __hd_reach . l coded . l moved . . k y one . . k y two ) . . k y three
        ( _h4_edge_luma . . k r y + at_y * 4 * edge ? upright 1 . k step . k step upright @ H4Bounds { . . k y alpha . . k y beta limit on } == kind 4 )
    } {}
    ? | ! . k chroma != 0 & edge 1 { ^ } {}
    // two samples of each plane for a block of luma
    : v128 limit ? plain {
        : v128 coded ( nurl_v128_packs32 . l coded . l coded )
        : v128 moved ( nurl_v128_packs32 . l moved . l moved )
        ( __hd_reach coded moved . . k c one . . k c two )
    } . . k c three
    ( _h4_edge_chroma . . k r cb . . k r cr + at_c * 2 * edge ? upright 1 . k half . k half upright @ H4Bounds {
        . . k c alpha . . k c beta limit ( nurl_v128_and . k planes ( nurl_v128_packs32 on on ) )
    } == kind 4 )
}

inline @ __hd_none H4Lanes l → b { ^ == 65535 ( nurl_v128_eqmask8 ( nurl_v128_or . l coded . l moved ) ( nurl_v128_zero ) ) }

inline @ __hd_no_steps → H4Steps { : v128 z ( nurl_v128_zero ) ^ @ H4Steps { z z z z z } }

// Filter macroblock row `y`.
@ _h4_deblock_row H4Mbs m ( Vec H4Edges ) slices ( Vec i ) tables ( Vec i ) chroma_qps H4Rows r i y b grey → v {
    : i w . m w
    : ~ H4Look k @ H4Look { ( slice_from_vec [i] tables ) ( slice_from_vec [i] chroma_qps ) ( _h4_seen m ) r w grey * 16 w * 8 w -1 F ( __hd_no_steps ) F ( nurl_v128_zero ) ( __hd_no_steps ) }
    : ~ i x 0
    ~ < x w {
        : i slice # i ( vec_at [i32] . m slice + * y w x )
        ? >= slice 0 {
            : H4Edges e ( vec_at [H4Edges] slices slice )
            ? != . e off 1 { ( __hd_block k e slice x y ) } {}
        } {}
        = x + x 1
    }
}

// Whether the edge towards macroblock `other` is filtered at all.
@ __hd_open inout H4Look k H4Edges e i addr i other → b {
    : i32 there ( slice_at [i32] . . k m slice other )
    ^ & >= there # i32 0 | != . e off 2 == there ( slice_at [i32] . . k m slice addr )
}

@ __hd_block inout H4Look k H4Edges e i slice i x i y → v {
    : i w . k w
    : i addr + * y w x
    : i row * - y . . k r first w
    : i words * H4_MOTION + row x
    : ( Slice i32 ) here ( __hd_words . . k r motion words )
    : i at_y + * * row 16 16 * x 16
    : i at_c + * * row 8 8 * x 8
    : i kind # i ( slice_at [i32] . . k m kind addr )
    : i coded # i ( slice_at [i32] . . k m coded addr )
    : i qp # i ( slice_at [u] . . k m qp addr )
    : b intra != 0 & kind H4_INTRA
    // Inside, a macroblock of one vector has only its coefficients' edges.
    : b still != 0 & kind H4_WHOLE
    : b plain & & still ! intra == 0 & coded 65535
    : i across ? != 0 & kind H4_DCT8 2 1
    // and one whose quarters move as one nothing else in the middle of them
    : b quarters != 0 & kind | H4_QUARTERS H4_WHOLE
    : H4Lanes no @ H4Lanes { ( nurl_v128_zero ) ( nurl_v128_zero ) }
    : ~ i way 0
    ~ < way 2 {
        : b upright == way 0
        ? ? upright > x 0 > y 0 {
            : i other - addr ? upright 1 w
            ? ( __hd_open k e addr other ) {
                : i other_kind # i ( slice_at [i32] . . k m kind other )
                : i other_qp # i ( slice_at [u] . . k m qp other )
                : i other_coded # i ( slice_at [i32] . . k m coded other )
                : ( Slice i32 ) there ( __hd_words . . k r motion - words * H4_MOTION ? upright 1 w )
                ? != 0 & | kind other_kind H4_INTRA {
                    ( __hd_between k e slice qp other_qp )
                    ( __hd_edge k upright 0 at_y at_c 4 no )
                } {
                    : i bits & | coded >> other_coded ? upright 3 12 ? upright 4369 15
                    // two of one vector each, the same one
                    : b alike & & still != 0 & other_kind H4_WHOLE ( __hd_same there here )
                    ? & alike == bits 0 {} {
                        : v128 moved ? alike ( nurl_v128_zero ) ( __hd_across there 3 here 0 upright )
                        : H4Lanes l @ H4Lanes { ( __hd_bits bits 0 ? upright 4 1 ) moved }
                        ? ! ( __hd_none l ) {
                            ( __hd_between k e slice qp other_qp )
                            ( __hd_edge k upright 0 at_y at_c 0 l )
                        } {}
                    }
                }
            } {}
        } {}
        ? ! plain {
            ( __hd_between k e slice qp qp )
            : ~ i edge across
            ~ < edge 4 {
                ? intra { ( __hd_edge k upright edge at_y at_c 3 no ) } {
                    : i shift ? upright edge * 4 edge
                    : i bits & | >> coded shift >> coded - shift ? upright 1 4 ? upright 4369 15
                    : b alike | still & quarters != 0 & edge 1
                    ? & alike == bits 0 {} {
                        : v128 moved ? alike ( nurl_v128_zero ) ( __hd_across here - edge 1 here edge upright )
                        : H4Lanes l @ H4Lanes { ( __hd_bits bits 0 ? upright 4 1 ) moved }
                        ? ! ( __hd_none l ) { ( __hd_edge k upright edge at_y at_c 0 l ) } {}
                    }
                }
                = edge + edge across
            }
        } {}
        = way + way 1
    }
}
