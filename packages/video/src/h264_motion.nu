// packages/video/src/h264_motion.nu — where a block's vector is guessed from
// (ITU-T H.264, 8.4.1).
//
// A vector is sent as the difference from what the blocks beside it did, or
// not at all: a skipped macroblock moves as they do, and a B one can take
// its motion from the picture that comes after it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_state.nu`

// Which macroblocks beside the current one may be looked at: of the same
// slice, and decoded. In a frame of pairs (h264_pairs.nu) the pair to the
// left may be of the other kind, two rows beside two fields; then different
// parts of it lie beside the upper and the lower half of this macroblock.
: H4Beside {
    b left
    b low  // the left one, seen from the lower half
    b mixed  // the pair to the left is of the other kind
    b sound  // …and may be predicted from: all samples there are intra
    b top
    b right
    b corner
}

// The macroblock whose motion is being found: its words begin at `at`, a row
// of macroblocks is `row` words.
: H4Spot { i at i row H4Beside near }

// A block's motion in one list. `ref` -1: it does not use the list, or is not
// predicted from a picture; -2: there is no such block.
: H4Near { i ref i32 mv }

inline @ __hv_of ( Slice i32 ) mo i at i list i x i y → H4Near {
    : ( Slice i32 ) o ( slice_window [i32] mo at H4_MOTION )
    : i32 word ( slice_at [i32] o | H4_REFS | * list 4 | >> x 1 & y 2 )
    ^ @ H4Near { ? < word 0 -1 & # i word 31 ( slice_at [i32] o | * list 16 | * y 4 x ) }
}

@ __hv_none → H4Near { ^ @ H4Near { -2 0 } }

// The same beside a pair of the other kind: the macroblock at `at` holds what
// lies left of each row of blocks, a reference for every row.
@ __hv_beside ( Slice i32 ) mo i at i list i y → H4Near {
    : ( Slice i32 ) o ( slice_window [i32] mo at H4_MOTION )
    : i32 word ( slice_at [i32] o | H4_REFS | * list 4 ^^ y 1 )
    ^ @ H4Near { ? < word 0 -1 & # i word 31 ( slice_at [i32] o | * list 16 | * y 4 3 ) }
}

// The block at (x, y), counted in blocks of four samples from the current
// macroblock's first: -1 is the macroblock to the left or above, 4 the one
// past the right end of those above. Blocks inside are taken to be decoded.
@ __hv_near ( Slice i32 ) mo H4Spot s i list i x i y → H4Near {
    ? >= y 0 {
        ? >= x 0 { ^ ( __hv_of mo . s at list x y ) } {}
        ? ! . . s near left { ^ ( __hv_none ) } {}
        ? . . s near mixed { ^ ( __hv_beside mo - . s at H4_MOTION list y ) } {}
        ^ ( __hv_of mo - . s at H4_MOTION list + x 4 y )
    } {}
    ? < x 0 {
        ? ! . . s near corner { ^ ( __hv_none ) } {}
        ^ ( __hv_of mo - - . s at . s row H4_MOTION list + x 4 + y 4 )
    } {}
    ? < x 4 {
        ? ! . . s near top { ^ ( __hv_none ) } {}
        ^ ( __hv_of mo - . s at . s row list x + y 4 )
    } {}
    ? ! . . s near right { ^ ( __hv_none ) } {}
    ^ ( __hv_of mo + - . s at . s row H4_MOTION list - x 4 + y 4 )
}

// The place of a block in decoding order.
inline @ _h4_order i x i y → i { ^ | | | & x 1 << & y 1 1 << & x 2 1 << & y 2 2 }

// The block past the top right corner of the one at (x, y), `w` wide, or
// where that is not decoded yet the one past its top left corner.
@ __hv_diagonal ( Slice i32 ) mo H4Spot s i list i x i y i w → H4Near {
    : i cx + x w
    : i cy - y 1
    : b there ? < cy 0 T & < cx 4 < ( _h4_order cx cy ) ( _h4_order x y )
    ? there {
        : H4Near c ( __hv_near mo s list cx cy )
        ? != . c ref -2 { ^ c } {}
    } {}
    // What is left and above lies in another row of the pair than what is
    // left alone.
    ? & & == x 0 >= cy 0 & . . s near mixed . . s near left { ^ ( __hv_beside mo + . s at H4_MOTION list cy ) } {}
    ^ ( __hv_near mo s list - x 1 cy )
}

inline @ __hv_median i a i b i c → i {
    : i low ? < a b a b
    : i high ? < a b b a
    ^ ? < c low low ? > c high high c
}

@ __hv_middle H4Near a H4Near b H4Near c i ref → i32 {
    // only one there is, on the left: it speaks for all three
    ? & & == . b ref -2 == . c ref -2 != . a ref -2 { ^ . a mv } {}
    : b ea == . a ref ref
    : b eb == . b ref ref
    : b ec == . c ref ref
    ? & & ea ! eb ! ec { ^ . a mv } {}
    ? & & eb ! ea ! ec { ^ . b mv } {}
    ? & & ec ! ea ! eb { ^ . c mv } {}
    ^ ( _h4_mv ( __hv_median ( _h4_mv_x . a mv ) ( _h4_mv_x . b mv ) ( _h4_mv_x . c mv ) ) ( __hv_median ( _h4_mv_y . a mv ) ( _h4_mv_y . b mv ) ( _h4_mv_y . c mv ) ) )
}

// The guess for the partition of `w` × `h` blocks at (x, y) that refers to
// `ref`.
@ _h4_guess ( Slice i32 ) mo H4Spot s i list i x i y i w i h i ref → i32 {
    : H4Near a ( __hv_near mo s list - x 1 y )
    ? & == w 4 == h 2 {
        ? == y 0 {
            : H4Near b ( __hv_near mo s list x -1 )
            ? == . b ref ref { ^ . b mv } {}
        } { ? == . a ref ref { ^ . a mv } {} }
    } {}
    ? & == w 2 == h 4 {
        ? == x 0 { ? == . a ref ref { ^ . a mv } {} } {
            : H4Near c ( __hv_diagonal mo s list x y w )
            ? == . c ref ref { ^ . c mv } {}
        }
    } {}
    ^ ( __hv_middle a ( __hv_near mo s list x - y 1 ) ( __hv_diagonal mo s list x y w ) ref )
}

// The vector of a skipped macroblock of a P slice.
@ _h4_skip_guess ( Slice i32 ) mo H4Spot s → i32 {
    ? | ! . . s near left ! . . s near top { ^ # i32 0 } {}
    : H4Near a ( __hv_near mo s 0 -1 0 )
    ? & == . a ref 0 == . a mv # i32 0 { ^ # i32 0 } {}
    : H4Near b ( __hv_near mo s 0 0 -1 )
    ? & == . b ref 0 == . b mv # i32 0 { ^ # i32 0 } {}
    ^ ( __hv_middle a b ( __hv_diagonal mo s 0 0 0 4 ) 0 )
}

// Write a vector for `w` × `h` blocks at (x, y).
@ _h4_set_mv ( Slice i32 ) mo i at i list i x i y i w i h i32 mv → v {
    : ( Slice i32 ) o ( slice_window [i32] mo + + at * list 16 * 4 y * 4 h )
    ? == w 4 {
        : v128 four ( nurl_v128_bcast32 # i mv )
        : ~ i r 0
        ~ < r h { ( slice_put_v128_i32 o * r 4 four ) = r + r 1 }
        ^
    } {}
    : ~ i r x
    ~ < r * 4 h {
        ( slice_put [i32] o r mv )
        ? == w 2 { ( slice_put [i32] o + r 1 mv ) } {}
        = r + r 4
    }
}

// The same for the four blocks of a quarter, (x, y) its first.
inline @ __hv_quarter ( Slice i32 ) mo i at i list i x i y i32 mv → v {
    : ( Slice i32 ) o ( slice_window [i32] mo + + + at * list 16 * y 4 x 6 )
    ( slice_put [i32] o 0 mv )
    ( slice_put [i32] o 1 mv )
    ( slice_put [i32] o 4 mv )
    ( slice_put [i32] o 5 mv )
}

// Write what the quarters under those blocks refer to.
@ _h4_set_ref ( Slice i32 ) mo i at i list i x i y i w i h i32 word → v {
    : ( Slice i32 ) o ( slice_window [i32] mo + + at H4_REFS * list 4 4 )
    : i q | >> x 1 & y 2
    ( slice_put [i32] o q word )
    ? == w 4 { ( slice_put [i32] o | q 1 word ) } {}
    ? == h 4 {
        ( slice_put [i32] o | q 2 word )
        ? == w 4 { ( slice_put [i32] o 3 word ) } {}
    } {}
}

// Lanes that are not 0 where one of the sixteen words at `from` is not the
// first of them.
inline @ __hv_differ ( Slice i32 ) o i from → v128 {
    : v128 first ( nurl_v128_bcast32 # i ( slice_at [i32] o from ) )
    : v128 ab ( nurl_v128_or ( nurl_v128_xor first ( slice_v128_i32 o from ) ) ( nurl_v128_xor first ( slice_v128_i32 o + from 4 ) ) )
    ^ ( nurl_v128_or ab ( nurl_v128_or ( nurl_v128_xor first ( slice_v128_i32 o + from 8 ) ) ( nurl_v128_xor first ( slice_v128_i32 o + from 12 ) ) ) )
}

// Whether all sixteen blocks move alike.
@ _h4_uniform ( Slice i32 ) mo i at → b {
    : ( Slice i32 ) o ( slice_window [i32] mo at H4_MOTION )
    // the two lists' vectors, sixteen each, then the two lists' pictures
    ^ == 65535 ( nurl_v128_eqmask8 ( nurl_v128_or
    ( nurl_v128_or ( __hv_differ o 0 ) ( __hv_differ o 16 ) )
    ( nurl_v128_or ( nurl_v128_xor ( nurl_v128_bcast32 # i ( slice_at [i32] o 32 ) ) ( slice_v128_i32 o 32 ) )
    ( nurl_v128_xor ( nurl_v128_bcast32 # i ( slice_at [i32] o 36 ) ) ( slice_v128_i32 o 36 ) ) ) ) ( nurl_v128_zero ) )
}

// ── Motion taken from another picture ───────────────────────────────

// What a B slice needs for it: how the first picture of its second list
// moved, whether that is a short-term reference, and for each place in the
// first list the picture's number, the scale its vectors take and whether
// they are to be scaled at all.
: H4Direct {
    b spatial
    b by_quarters  // direct_8x8_inference_flag: a quarter moves as its corner does
    b near_term
    ( Slice i ) uids0  // of the first list
    ( Slice i ) scales  // -10000: take the vector as it is
    ( Slice i ) uids1  // of the second list
}

// Where a macroblock finds the one in the same place of that picture, when one
// is a frame's and the other a field's (8.4.1.2.1).
: H4Way {
    i kind
    i parity  // of the current macroblock: 0 a frame's, 1 or 2 a field's
    i nearer  // which field of the other picture is nearer in time, 0 or 1
}

: i H4_WAY_SAME 0  // both are alike
: i H4_WAY_APART 1  // a frame's, and the other picture is two fields
: i H4_WAY_PAIRS 2  // the other is a frame, maybe one of pairs

// How that picture moved, `w` macroblocks a row.
: H4Col { ( Slice i32 ) frame i w H4Way way }

// Whether a macroblock in a frame is a field's: its references are to fields,
// and where it has none the word says so (h264_pairs.nu).
@ _h4_of_field ( Slice i32 ) mo i at → b {
    : i word # i ( slice_at [i32] mo + at H4_REFS )
    ^ ? < word 0 == word -2 != 3 & >> word 5 3
}

// Take to `out` what moved in the place of macroblock (x, y) there, as if it
// had been one of the same kind; `y` counts rows of the frame, or of the
// field. Only the blocks in the corners are filled in, for where there are
// fields a quarter moves as its corner does. `raw`: the vectors are only to
// be looked at, not to be used.
@ _h4_bring ( Slice i32 ) out H4Col c b raw i x i y → v {
    : i w . c w
    : i parity . . c way parity
    : b apart == . . c way kind H4_WAY_APART
    // the rows of the pair it is in, or of its place in the field
    : i first ? == parity 0 & y -2 * 2 y
    : b field | apart ( _h4_of_field . c frame * H4_MOTION + * first w x )
    : ~ i q 0
    ~ < q 4 {
        : i qx & q 1
        : i qy >> q 1
        : ~ i row y
        : ~ i line * 3 qy
        : ~ i turn 0
        ? == parity 0 {
            ? field {
                = row ? apart >> y 1 + first . . c way nearer
                = line + * 2 & y 1 qy
                = turn 2
            } {}
        } {
            ? field { = row + first - parity 1 } {
                = row + first qy
                = line * 2 qy
                = turn 1
            }
        }
        : ( Slice i32 ) o ( slice_window [i32] . c frame * H4_MOTION + * row w x H4_MOTION )
        : ~ i list 0
        ~ < list 2 {
            : ~ i32 mv ( slice_at [i32] o + * 16 list + * 4 line * 3 qx )
            : ~ i word # i ( slice_at [i32] o + + H4_REFS * 4 list + * 2 >> line 1 qx )
            ? & ! raw != turn 0 {
                = mv ( _h4_mv ( _h4_mv_x mv ) ? == turn 1 / ( _h4_mv_y mv ) 2 * 2 ( _h4_mv_y mv ) )
                ? >= word 0 { = word ? == turn 1 | & word -97 * 32 parity | word 96 } {}
            } {}
            ( slice_put [i32] out + * 16 list + * 12 qy * 3 qx mv )
            ( slice_put [i32] out + + H4_REFS * 4 list q # i32 word )
            = list + list 1
        }
        = q + q 1
    }
}

// How the block at (x, y) moved in that picture: its reference and vector
// in the list it used, the first one if both.
@ __hv_there ( Slice i32 ) col i at i x i y → H4Near {
    : ( Slice i32 ) o ( slice_window [i32] col at H4_MOTION )
    : i q | >> x 1 & y 2
    : i block | * y 4 x
    : i32 first ( slice_at [i32] o | H4_REFS q )
    ? >= first 0 { ^ @ H4Near { # i first ( slice_at [i32] o block ) } } {}
    : i32 second ( slice_at [i32] o | | H4_REFS 4 q )
    ? >= second 0 { ^ @ H4Near { # i second ( slice_at [i32] o | 16 block ) } } {}
    ^ @ H4Near { -1 0 }
}

inline @ __hv_lower i a i b → i { ^ ? & >= a 0 >= b 0 ? < a b a b ? > a b a b }

inline @ __hv_scaled i32 mv i scale → i32 {
    ^ ( _h4_mv >> + * scale ( _h4_mv_x mv ) 128 8 >> + * scale ( _h4_mv_y mv ) 128 8 )
}

// Fill in the motion of the quarters whose bits are set in `quarters`. `col`
// is the other picture's motion, with this macroblock's words at `col_at`.
simd @ _h4_direct ( Slice i32 ) mo H4Spot s H4Direct d ( Slice i32 ) col i col_at i quarters → v {
    ? . d spatial { ( __hv_spatial mo s d col col_at quarters ) } { ( __hv_temporal mo s d col col_at quarters ) }
}

@ __hv_spatial ( Slice i32 ) mo H4Spot s H4Direct d ( Slice i32 ) col i col_at i quarters → v {
    // one reference and one vector a list for the whole macroblock
    : ~ i refs 0
    : ~ i mv0 0
    : ~ i mv1 0
    : ~ i list 0
    ~ < list 2 {
        : H4Near a ( __hv_near mo s list -1 0 )
        : H4Near b ( __hv_near mo s list 0 -1 )
        : H4Near c ( __hv_diagonal mo s list 0 0 4 )
        : i ref ( __hv_lower . a ref ( __hv_lower . b ref . c ref ) )
        : i32 mv ? >= ref 0 ( __hv_middle a b c ref ) # i32 0
        = refs | refs << + ? < ref 0 -1 ref 1 * list 8
        ? == list 0 { = mv0 # i mv } { = mv1 # i mv }
        = list + list 1
    }
    : ~ i ref0 - & refs 255 1
    : ~ i ref1 - >> refs 8 1
    ? & < ref0 0 < ref1 0 { = ref0 0 = ref1 0 = mv0 0 = mv1 0 } {}
    : i32 word0 ? < ref0 0 # i32 -1 # i32 + * 32 ( slice_at [i] . d uids0 ref0 ) ref0
    : i32 word1 ? < ref1 0 # i32 -1 # i32 + * 32 ( slice_at [i] . d uids1 ref1 ) ref1
    // Only a vector to the nearest picture may be left out, below.
    : b alike | ! . d near_term & | != ref0 0 == mv0 0 | != ref1 0 == mv1 0
    ? & alike == quarters 15 {
        ( _h4_set_ref mo . s at 0 0 0 4 4 word0 )
        ( _h4_set_ref mo . s at 1 0 0 4 4 word1 )
        ( _h4_set_mv mo . s at 0 0 0 4 4 # i32 mv0 )
        ( _h4_set_mv mo . s at 1 0 0 4 4 # i32 mv1 )
        ^
    } {}
    : ~ i q 0
    ~ < q 4 {
        ? != 0 & >> quarters q 1 {
            : i x * 2 & q 1
            : i y & q 2
            ( slice_put [i32] mo + + . s at H4_REFS q word0 )
            ( slice_put [i32] mo + + + . s at H4_REFS 4 q word1 )
            ? . d by_quarters {
                : b still ( __hv_rests d col col_at * 3 & q 1 * 3 >> q 1 )
                ( __hv_quarter mo . s at 0 x y ? & still == ref0 0 # i32 0 # i32 mv0 )
                ( __hv_quarter mo . s at 1 x y ? & still == ref1 0 # i32 0 # i32 mv1 )
            } {
                : ~ i k 0
                ~ < k 4 {
                    : i bx + x & k 1
                    : i by + y >> k 1
                    : b still ( __hv_rests d col col_at bx by )
                    ( _h4_set_mv mo . s at 0 bx by 1 1 ? & still == ref0 0 # i32 0 # i32 mv0 )
                    ( _h4_set_mv mo . s at 1 bx by 1 1 ? & still == ref1 0 # i32 0 # i32 mv1 )
                    = k + k 1
                }
            }
        } {}
        = q + q 1
    }
}

// Whether the block at (x, y) hardly moved there: then it does not move here,
// where it refers to the nearest picture.
@ __hv_rests H4Direct d ( Slice i32 ) col i at i x i y → b {
    ? ! . d near_term { ^ F } {}
    : H4Near there ( __hv_there col at x y )
    ? | < . there ref 0 != 0 & . there ref 31 { ^ F } {}
    : i mx ( _h4_mv_x . there mv )
    : i my ( _h4_mv_y . there mv )
    ^ & & >= mx -1 <= mx 1 & >= my -1 <= my 1
}

@ __hv_temporal ( Slice i32 ) mo H4Spot s H4Direct d ( Slice i32 ) col i col_at i quarters → v {
    : ~ i q 0
    ~ < q 4 {
        ? != 0 & >> quarters q 1 {
            : i x * 2 & q 1
            : i y & q 2
            : ~ i k 0
            ~ < k 4 {
                : i bx + x & k 1
                : i by + y >> k 1
                : H4Near there ? . d by_quarters ( __hv_there col col_at * 3 & q 1 * 3 >> q 1 ) ( __hv_there col col_at bx by )
                : ~ i ref0 0
                ? >= . there ref 0 {
                    // the first place of this slice's list that holds what
                    // the block there referred to
                    : i uid >> . there ref 5
                    : ~ i j - ( slice_len [i] . d uids0 ) 1
                    ~ >= j 0 { ? == ( slice_at [i] . d uids0 j ) uid { = ref0 j } {} = j - j 1 }
                } {}
                ? == k 0 {
                    ( _h4_set_ref mo . s at 0 x y 2 2 # i32 + * 32 ( slice_at [i] . d uids0 ref0 ) ref0 )
                    ( _h4_set_ref mo . s at 1 x y 2 2 # i32 * 32 ( slice_at [i] . d uids1 0 ) )
                } {}
                : i scale ( slice_at [i] . d scales ref0 )
                : i32 far . there mv
                : i32 a ? == scale -10000 far ( __hv_scaled far scale )
                ( _h4_set_mv mo . s at 0 bx by 1 1 a )
                ( _h4_set_mv mo . s at 1 bx by 1 1 ? == scale -10000 # i32 0 ( _h4_mv - ( _h4_mv_x a ) ( _h4_mv_x far ) - ( _h4_mv_y a ) ( _h4_mv_y far ) ) )
                = k + k 1
            }
        } {}
        = q + q 1
    }
}
