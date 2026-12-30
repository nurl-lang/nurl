// packages/video/src/h264_mb.nu — one macroblock, from its bits to what has to
// be done for it (ITU-T H.264, 7.3.5).
//
// Reads what the macroblock is, how it is predicted and its coefficients,
// and works out its vectors on the way, for the next one's depend on them.
// The samples are made afterwards (h264_recon.nu). Both entropy codings go
// through the same steps; each element is read by one or the other.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/front.nu`
$ `h264_bits.nu`
$ `h264_slice.nu`
$ `h264_cavlc.nu`
$ `h264_cabac.nu`
$ `h264_syntax.nu`
$ `h264_state.nu`
$ `h264_tables.nu`
$ `h264_deblock.nu`
$ `h264_motion.nu`
$ `h264_intra.nu`
$ `h264_inter.nu`
$ `h264_idct.nu`

// What stays the same through a slice.
: H4Slicing {
    i kind
    b grey
    b cabac
    b field  // the macroblocks are of one field
    b dct8  // transform_8x8_mode_flag
    b constrained  // intra from intra alone
    b direct8  // direct_8x8_inference_flag
    i refs0
    i refs1
    i cb_offset
    i cr_offset
    i weighting  // 0 none, 1 sent in the slice, 2 by distance in time
    ( Vec i32 ) weights  // as in H4Slice, or for 2 of each pair of references
    i luma_shift
    i chroma_shift
    // for direct prediction, as in H4Direct
    b spatial
    b near_term
    ( Vec i ) uids0
    ( Vec i ) stretches
    ( Vec i ) uids1
    H4Way way  // how to find what moved where in the first picture of the second list
}

// All that stays the same while a row of macroblocks is worked on: the slice,
// the tables, the picture's memory of its macroblocks, and the rows and
// pictures the samples come from and go to. Every function here needs some
// of it, so it is handed on by its address; nothing in it is given a new
// value on the way.
: H4Scene {
    // as in H4Slicing, and how many macroblocks a row there are in `m`
    i kind
    i w
    b grey
    b cabac
    b field
    b dct8
    b constrained
    b direct8
    i refs0
    i refs1
    i cb_offset
    i cr_offset
    i weighting
    ( Slice i32 ) weights
    i luma_shift
    i chroma_shift
    H4Direct direct
    // as in H4Tables
    H4Codes vlc
    ( Slice i ) places8
    ( Slice i ) scan4
    ( Slice i ) scan8
    ( Slice i ) chroma_qps
    ( Slice i32 ) plain
    ( Slice i ) cbps
    ( Slice i32 ) scales  // _h4_scales of the picture parameter set
    H4Seen m
    H4Rows r
    i step  // from one row of luma to the next one of the same macroblock
    H4Col col  // how the first picture of the second list moved
    ( Slice H4Plane ) planes  // of the pictures referred to, three each, the first list's and then the second's
    ( Slice ( Front u ) ) fronts  // and those pictures
}

@ _h4_scene H4Slicing s H4Tables t ( Slice i32 ) scales H4Seen m i w H4Rows r i step H4Col col ( Slice H4Plane ) planes ( Slice ( Front u ) ) fronts → H4Scene {
    ^ @ H4Scene {
        . s kind w . s grey . s cabac . s field . s dct8 . s constrained . s direct8 . s refs0 . s refs1 . s cb_offset . s cr_offset
        . s weighting ( slice_from_vec [i32] . s weights ) . s luma_shift . s chroma_shift
        @ H4Direct { . s spatial . s direct8 . s near_term ( slice_from_vec [i] . s uids0 ) ( slice_from_vec [i] . s stretches ) ( slice_from_vec [i] . s uids1 ) }
        ( _h4_codes . t vlc ) ( slice_from_vec [i] ? . s field . t field_places8 . t places8 )
        ( slice_from_vec [i] ? . s field . t field_scan4 . t scan4 ) ( slice_from_vec [i] ? . s field . t field_scan8 . t scan8 )
        ( slice_from_vec [i] . t chroma_qps ) ( slice_from_vec [i32] . t plain ) ( slice_from_vec [i] . t cbps )
        scales m r step col planes fronts
    }
}

// What a macroblock is worked on with, and what is known of the current one.
: H4Work {
    ( Vec i32 ) coef  // 24 blocks of 16, in decoding order: Y, Cb, Cr
    ( Vec i32 ) dc  // 16 first coefficients
    ( Vec i ) levels
    ( Vec u ) line  // neighbours in intra prediction
    H4Room room
    ( Vec i ) parts  // what is predicted alike: x, y, width, height in blocks
    ( Vec i32 ) there  // how another picture's macroblock moved, made to fit this one
    i slice  // which slice of the picture it is in
    i addr
    i x
    i y  // of the rows of its picture, or of its field where it is one of a pair of fields
    i seat  // its place in what is kept of two rows
    i words  // its place in the motion of the rows at hand
    i at_y  // where its first sample of luma lies in them
    i at_c  // …and of chroma
    H4Beside near
    i kind
    i cbp
    i qp
    b qp_moved  // the last macroblock changed it
    i mode16
    i mode_chroma
    i used  // by the slice so far: which pictures of its lists, as their planes are numbered
}

@ _h4_work → H4Work {
    ^ @ H4Work {
        ( vec_zeroed [i32] 384 ) ( vec_zeroed [i32] 16 )
        ( vec_zeroed [i] 64 ) ( vec_zeroed [u] H4_LINE ) ( _h4_room ) ( vec_with_cap [i] 64 ) ( vec_zeroed [i32] H4_MOTION )
        0 0 0 0 0 0 0 0 @ H4Beside { F F F F F F F } 0 0 0 F 0 0 0
    }
}

inline @ _h4_mb_kind inout H4Scene sc i addr → i { ^ # i ( slice_at [i32] . . sc m kind addr ) }

inline @ _h4_mb_is inout H4Scene sc b there i addr i flags → i { ^ ? & there != 0 & ( _h4_mb_kind sc addr ) flags 1 0 }

// Set the work on macroblock `addr` and see what is beside it.
@ _h4_begin inout H4Work k inout H4Scene sc i addr → v {
    : i w . sc w
    = . k addr addr
    = . k x % addr w
    = . k y / addr w
    = . k seat + w . k x
    : i row - . k y . . sc r first
    = . k words * H4_MOTION + * row w . k x
    = . k at_y + * * 256 row w * 16 . k x
    = . k at_c + * * 64 row w * 8 . k x
    : b left & > . k x 0 == . k slice # i ( slice_at [i32] . . sc m slice ? > . k x 0 - addr 1 addr )
    = . k near @ H4Beside {
        left left F T
        & > . k y 0 == . k slice # i ( slice_at [i32] . . sc m slice ? > . k y 0 - addr w addr )
        & & > . k y 0 < + . k x 1 w == . k slice # i ( slice_at [i32] . . sc m slice ? > . k y 0 + - addr w 1 addr )
        & & > . k y 0 > . k x 0 == . k slice # i ( slice_at [i32] . . sc m slice ? & > . k y 0 > . k x 0 - - addr w 1 addr )
    }
    ( vec_clear [i] . k parts )
}

// Note down what the macroblock came to.
@ _h4_mb_note inout H4Work k inout H4Scene sc → v {
    ( slice_put [i32] . . sc m slice . k addr # i32 . k slice )
    ( slice_put [i32] . . sc m kind . k addr # i32 . k kind )
    ( slice_put [i32] . . sc m cbp . k addr # i32 . k cbp )
    ( slice_put [u] . . sc m qp . k addr # u . k qp )
    ( slice_put [u] . . sc m chroma_mode . k addr # u . k mode_chroma )
}

@ _h4_mb_fill ( Slice u ) v i at i n i x → v {
    : ( Slice u ) o ( slice_window [u] v at n )
    : ~ i k 0
    ~ < k n { ( slice_put [u] o k # u x ) = k + k 1 }
}

// No coefficients at all.
@ _h4_mb_no_counts inout H4Work k inout H4Scene sc → v {
    ( _h4_mb_fill . . sc m count * . k seat 24 24 0 )
    ( slice_put [i32] . . sc m coded . k addr # i32 0 )
}

// It does not move: predicted from no other picture.
@ _h4_mb_no_motion inout H4Scene sc i at → v {
    : ( Slice i32 ) o ( slice_window [i32] . . sc r motion at H4_MOTION )
    : ~ i j 0
    ~ < j 32 { ( slice_put [i32] o j # i32 0 ) = j + j 1 }
    ~ < j 40 { ( slice_put [i32] o j # i32 -1 ) = j + j 1 }
}

@ __mb_part inout H4Work k i x i y i w i h → v {
    ( vec_push [i] . k parts x )
    ( vec_push [i] . k parts y )
    ( vec_push [i] . k parts w )
    ( vec_push [i] . k parts h )
}

@ __mb_direct inout H4Work k inout H4Scene sc i quarters → v {
    : i at . k words
    // it goes by how the first picture of the second list moves
    = . k used | . k used << 1 . sc refs0
    : H4Spot here @ H4Spot { at * H4_MOTION . sc w . k near }
    ? == . . . sc col way kind H4_WAY_SAME {
        ( _h4_direct . . sc r motion here . sc direct . . sc col frame * H4_MOTION + * . k y . . sc col w . k x quarters )
    } {
        : ( Slice i32 ) there ( slice_from_vec [i32] . k there )
        ( _h4_bring there . sc col . . sc direct spatial . k x . k y )
        ( _h4_direct . . sc r motion here . sc direct there 0 quarters )
    }
    ? & == quarters 15 ( _h4_uniform . . sc r motion at ) {
        = . k kind | . k kind H4_WHOLE
        ( __mb_part k 0 0 4 4 )
        ^
    } {}
    : ~ i q 0
    ~ < q 4 {
        ? != 0 & >> quarters q 1 {
            : i x * 2 & q 1
            : i y & q 2
            ? . sc direct8 { ( __mb_part k x y 2 2 ) } {
                ( __mb_part k x y 1 1 ) ( __mb_part k + x 1 y 1 1 ) ( __mb_part k x + y 1 1 1 ) ( __mb_part k + x 1 + y 1 1 1 )
            }
        } {}
        = q + q 1
    }
}

// A macroblock nothing is said of.
@ _h4_skip inout H4Work k inout H4Scene sc → v {
    : i at . k words
    = . k cbp 0
    = . k qp_moved F
    = . k mode_chroma 0
    ? == . sc kind H4_P {
        = . k kind | H4_SKIP H4_WHOLE
        : i32 mv ( _h4_skip_guess . . sc r motion @ H4Spot { at * H4_MOTION . sc w . k near } )
        ( _h4_set_mv . . sc r motion at 0 0 0 4 4 mv )
        ( _h4_set_mv . . sc r motion at 1 0 0 4 4 # i32 0 )
        ( _h4_set_ref . . sc r motion at 0 0 0 4 4 # i32 * 32 ( slice_at [i] . . sc direct uids0 0 ) )
        ( _h4_set_ref . . sc r motion at 1 0 0 4 4 # i32 -1 )
        ( __mb_part k 0 0 4 4 )
    } {
        = . k kind | | | H4_SKIP H4_DIRECT * 15 H4_DIRECT8 ? . sc direct8 H4_QUARTERS 0
        ( __mb_direct k sc 15 )
    }
    ( _h4_mb_no_counts k sc )
    ( _h4_mb_fill . . sc m mode * . k seat 16 16 2 )
    ? . sc cabac { ( _h4_mb_fill . . sc m mvd * . k seat 64 64 0 ) } {}
    ( _h4_mb_note k sc )
}

// Whether the macroblock is a skipped one; arithmetic-coded slices say so of
// each.
@ _h4_bin_skipped inout H4Cabac c inout H4Work k inout H4Scene sc → b {
    : i beside + ? & . . k near left == 0 & ( _h4_mb_kind sc - . k addr 1 ) H4_SKIP 1 0 ? & . . k near top == 0 & ( _h4_mb_kind sc - . k addr . sc w ) H4_SKIP 1 0
    ^ != 0 ( _h4_bin c + ? == . sc kind H4_P 11 24 beside )
}

// ── Coefficients ────────────────────────────────────────────────────

// How many coefficients the blocks to the left and above have, from the
// `count`s: of luma block (x, y), or of a chroma component's (`first` 16 or
// 20, `side` 2). -1 where there is no block.
: H4Counts { i left i top }

inline @ _h4_mb_counts inout H4Work k inout H4Scene sc i first i side i x i y → H4Counts {
    : i at + * . k seat 24 first
    ^ @ H4Counts {
        ? > x 0 # i ( slice_at [u] . . sc m count + at - + * y side x 1 ) ? . . k near left # i ( slice_at [u] . . sc m count + - at 24 + * y side - side 1 ) -1
        ? > y 0 # i ( slice_at [u] . . sc m count + at + * - y 1 side x ) ? . . k near top # i ( slice_at [u] . . sc m count + - at * 24 . sc w + * - side 1 side x ) -1
    }
}

// How a block's coefficients are told apart from the others'.
: H4Block {
    i cat  // as in _h4_cabac_block
    i scan  // where its scan begins in scan4
    i most
    i to  // the block of `coef`, or 24 for `dc`
}

// Read a block; answers its number of coefficients, -1 for damage.
simd @ __mb_block inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c H4Block one i left i top ( Slice i32 ) scale → i {
    : ( Slice i ) scan ( slice_window [i] . sc scan4 . one scan . one most )
    : ( Slice i32 ) out ? == . one to 24 ( slice_from_vec [i32] . k dc ) ( slice_window [i32] ( slice_from_vec [i32] . k coef ) * 16 . one to 16 )
    ? ! . sc cabac {
        : i nc ? == . one cat 3 -1 ? & >= left 0 >= top 0 >> + + left top 1 1 ? >= left 0 left ? >= top 0 top 0
        ^ ( _h4_cavlc b . sc vlc nc . one most scan scale 4 ( slice_from_vec [i] . k levels ) out )
    } {}
    // Where there is no neighbour an intra macroblock takes it to have some.
    : i none ? != 0 & . k kind H4_INTRA 1 0
    : i beside + ? < left 0 none ? > left 0 1 0 * 2 ? < top 0 none ? > top 0 1 0
    ? == 0 ( _h4_bin c + + 85 * 4 . one cat beside ) { ^ 0 } {}
    ^ ( _h4_cabac_block c . one cat . sc field . one most scan scale 4 . sc places8 ( slice_from_vec [i] . k levels ) out )
}

// Whether the neighbours have coefficients in the DC block `bit` of cbp.
@ _h4_mb_dc_beside inout H4Work k inout H4Scene sc i bit → H4Counts {
    ^ @ H4Counts {
        ? . . k near left & >> # i ( slice_at [i32] . . sc m cbp - . k addr 1 ) bit 1 -1
        ? . . k near top & >> # i ( slice_at [i32] . . sc m cbp - . k addr . sc w ) bit 1 -1
    }
}

@ _h4_mb_set_count inout H4Work k inout H4Scene sc i place i n → v { ( slice_put [u] . . sc m count + * . k seat 24 place # u ? > n 16 16 n ) }

// The luma coefficients. F for damage.
@ __mb_luma inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c → b {
    : b intra != 0 & . k kind H4_INTRA
    : i list ? intra 0 3
    : b whole != 0 & . k kind H4_I16
    ? whole {
        : H4Counts dc ? . sc cabac ( _h4_mb_dc_beside k sc 8 ) ( _h4_mb_counts k sc 0 4 0 0 )
        : i n ( __mb_block k sc b c @ H4Block { 0 16 16 24 } . dc left . dc top . sc plain )
        ? < n 0 { ^ F } {}
        ? > n 0 {
            = . k cbp | . k cbp 256
            ( _h4_luma_dc ( slice_from_vec [i32] . k dc ) # i ( slice_at [i32] ( _h4_scale4 . sc scales list . k qp ) 0 ) ( slice_from_vec [i32] . k coef ) )
        } {}
    } {}
    : ( Slice i32 ) scale ( _h4_scale4 . sc scales list . k qp )
    : ~ i coded 0
    : ~ i q 0
    ~ < q 4 {
        ? != 0 & >> . k cbp q 1 {
            : ~ i any 0
            ? & . sc cabac != 0 & . k kind H4_DCT8 {
                : ( Slice i32 ) out ( slice_window [i32] ( slice_from_vec [i32] . k coef ) * 64 q 64 )
                = any ( _h4_cabac_block c 5 . sc field 64 ( slice_window [i] . sc scan8 0 64 ) ( _h4_scale8 . sc scales ? intra 0 1 . k qp ) 6 . sc places8 ( slice_from_vec [i] . k levels ) out )
                : i place + * 2 & q 1 * 4 & q 2
                ( _h4_mb_set_count k sc place any ) ( _h4_mb_set_count k sc + place 1 any )
                ( _h4_mb_set_count k sc + place 4 any ) ( _h4_mb_set_count k sc + place 5 any )
            } {
                : ~ i j 0
                ~ < j 4 {
                    : i x + * 2 & q 1 & j 1
                    : i y + & q 2 >> j 1
                    : H4Counts near ( _h4_mb_counts k sc 0 4 x y )
                    : ~ i n 0
                    ? != 0 & . k kind H4_DCT8 {
                        // the four parts of an 8 x 8 block
                        : i nc ? & >= . near left 0 >= . near top 0 >> + + . near left . near top 1 1 ? >= . near left 0 . near left ? >= . near top 0 . near top 0
                        : ( Slice i32 ) out ( slice_window [i32] ( slice_from_vec [i32] . k coef ) * 64 q 64 )
                        = n ( _h4_cavlc b . sc vlc nc 16 ( slice_window [i] . sc scan8 + 64 * 16 j 16 ) ( _h4_scale8 . sc scales ? intra 0 1 . k qp ) 6 ( slice_from_vec [i] . k levels ) out )
                    } {
                        : H4Block one ? whole @ H4Block { 1 32 15 + * 4 q j } @ H4Block { 2 0 16 + * 4 q j }
                        = n ( __mb_block k sc b c one . near left . near top scale )
                    }
                    ? < n 0 { ^ F } {}
                    ( _h4_mb_set_count k sc + * 4 y x n )
                    = any + any n
                    ? > n 0 { = coded | coded << 1 + * 4 y x } {}
                    = j + j 1
                }
            }
            // an 8 x 8 block has coefficients everywhere or nowhere
            ? & > any 0 != 0 & . k kind H4_DCT8 { = coded | coded << 51 + * 2 & q 1 * 4 & q 2 } {}
        } {}
        = q + q 1
    }
    ( slice_put [i32] . . sc m coded . k addr # i32 coded )
    ^ T
}

@ __mb_chroma inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c → b {
    : i some & >> . k cbp 4 3
    ? == some 0 { ^ T } {}
    : b intra != 0 & . k kind H4_INTRA
    : ~ i comp 0
    ~ < comp 2 {
        : H4Counts dc ( _h4_mb_dc_beside k sc + 9 comp )
        : i n ( __mb_block k sc b c @ H4Block { 3 47 4 24 } . dc left . dc top . sc plain )
        ? < n 0 { ^ F } {}
        ? > n 0 {
            = . k cbp | . k cbp << 512 comp
            : i qp ( _h4_chroma_qp . sc chroma_qps . k qp ? == comp 0 . sc cb_offset . sc cr_offset )
            : ( Slice i32 ) scale ( _h4_scale4 . sc scales + + 1 comp ? intra 0 3 qp )
            ( _h4_chroma_dc ( slice_from_vec [i32] . k dc ) # i ( slice_at [i32] scale 0 ) ( slice_from_vec [i32] . k coef ) * 16 + 16 * 4 comp )
        } {}
        = comp + comp 1
    }
    ? != some 2 { ^ T } {}
    = comp 0
    ~ < comp 2 {
        : i qp ( _h4_chroma_qp . sc chroma_qps . k qp ? == comp 0 . sc cb_offset . sc cr_offset )
        : ( Slice i32 ) scale ( _h4_scale4 . sc scales + + 1 comp ? intra 0 3 qp )
        : i first + 16 * 4 comp
        : ~ i j 0
        ~ < j 4 {
            : H4Counts near ( _h4_mb_counts k sc first 2 & j 1 >> j 1 )
            : i n ( __mb_block k sc b c @ H4Block { 4 32 15 + first j } . near left . near top scale )
            ? < n 0 { ^ F } {}
            ( _h4_mb_set_count k sc + first j n )
            = j + j 1
        }
        = comp + comp 1
    }
    ^ T
}

// The quantiser's change, then all coefficients there are.
simd @ __mb_residual inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c → b {
    ( _h4_mb_no_counts k sc )
    ? & == 0 . k cbp == 0 & . k kind H4_I16 { = . k qp_moved F ^ T } {}
    : i delta ? . sc cabac ( _h4_bin_qp c . k qp_moved ) ( _h4_se b )
    ? | < delta -26 > delta 25 { ^ F } {}
    = . k qp_moved != delta 0
    = . k qp % + + . k qp delta 52 52
    ? ! ( __mb_luma k sc b c ) { ^ F } {}
    ^ ( __mb_chroma k sc b c )
}

// ── Intra ───────────────────────────────────────────────────────────

// The directions of the 16 blocks, or of the four quarters. A direction is
// guessed as the lower of the two beside it.
@ __mb_directions inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c → v {
    : b eight != 0 & . k kind H4_DCT8
    : i base * . k seat 16
    // Where a neighbour is no longer to be seen every guess is the mean. (Two
    // macroblocks may be to the left, of a pair of the other kind.)
    : b left & . . k near left ! & . sc constrained == 0 & ( _h4_mb_kind sc ? . . k near left - . k addr 1 . k addr ) H4_INTRA
    : b low ? . . k near mixed . . k near low left
    : b top & . . k near top ! & . sc constrained == 0 & ( _h4_mb_kind sc ? . . k near top - . k addr . sc w . k addr ) H4_INTRA
    : ~ i j 0
    ~ < j 16 {
        : i x | & j 1 & >> j 1 2
        : i y | & >> j 1 1 & >> j 2 2
        : i a ? > x 0 # i ( slice_at [u] . . sc m mode + base - + * y 4 x 1 ) ? ? < y 2 left low # i ( slice_at [u] . . sc m mode + - base 16 + * y 4 3 ) -1
        : i d ? > y 0 # i ( slice_at [u] . . sc m mode + base + * - y 1 4 x ) ? top # i ( slice_at [u] . . sc m mode + - base * 16 . sc w + 12 x ) -1
        : i guess ? | < a 0 < d 0 2 ? < a d a d
        : i other ? . sc cabac ( _h4_bin_direction c ) ? ( _h4_flag b ) -1 ( _h4_u b 3 )
        : i mode ? < other 0 guess ? < other guess other + other 1
        : i at + base + * y 4 x
        ( slice_put [u] . . sc m mode at # u mode )
        ? eight {
            ( slice_put [u] . . sc m mode + at 1 # u mode )
            ( slice_put [u] . . sc m mode + at 4 # u mode )
            ( slice_put [u] . . sc m mode + at 5 # u mode )
            = j + j 4
        } { = j + j 1 }
    }
}

@ __mb_intra inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c i kind → b {
    ( _h4_mb_no_motion sc . k words )
    ? & . sc cabac != . sc kind H4_I { ( _h4_mb_fill . . sc m mvd * . k seat 64 64 0 ) } {}
    = . k cbp 0
    ? == kind 0 {
        = . k kind H4_NXN
        ? . sc dct8 {
            : b eight ? . sc cabac != 0 ( _h4_bin c + 399 + ( _h4_mb_is sc . . k near left - . k addr 1 H4_DCT8 ) ( _h4_mb_is sc . . k near top - . k addr . sc w H4_DCT8 ) ) ( _h4_flag b )
            ? eight { = . k kind | H4_NXN H4_DCT8 } {}
        } {}
        ( __mb_directions k sc b c )
    } {
        = . k kind H4_I16
        : i n - kind 1
        = . k mode16 & n 3
        = . k cbp | << % / n 4 3 4 ? >= n 12 15 0
        ( _h4_mb_fill . . sc m mode * . k seat 16 16 2 )
    }
    = . k mode_chroma 0
    ? ! . sc grey {
        ? . sc cabac {
            : i beside + ? & . . k near left > # i ( slice_at [u] . . sc m chroma_mode ? . . k near left - . k addr 1 . k addr ) 0 1 0 ? & . . k near top > # i ( slice_at [u] . . sc m chroma_mode ? . . k near top - . k addr . sc w . k addr ) 0 1 0
            = . k mode_chroma ( _h4_bin_chroma_mode c beside )
        } {
            = . k mode_chroma ( _h4_ue b )
            ? > . k mode_chroma 3 { ^ F } {}
        }
    } {}
    ? == kind 0 { ? ! ( __mb_pattern k sc b c T ) { ^ F } {} } {}
    ? ! ( __mb_residual k sc b c ) { ^ F } {}
    ( _h4_mb_note k sc )
    ^ T
}

// coded_block_pattern.
@ __mb_pattern inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c b intra → b {
    ? . sc cabac {
        : i left ? . . k near left # i ( slice_at [i32] . . sc m cbp - . k addr 1 ) 15
        : i top ? . . k near top # i ( slice_at [i32] . . sc m cbp - . k addr . sc w ) 15
        = . k cbp ( _h4_bin_cbp c left top ! . sc grey )
        ^ T
    } {}
    : i code ( _h4_ue b )
    ? > code ? . sc grey 15 47 { ^ F } {}
    = . k cbp ( slice_at [i] . sc cbps + code ? . sc grey ? intra 96 112 ? intra 0 48 )
    ^ T
}

// ── Inter ───────────────────────────────────────────────────────────

// Of a B macroblock's kinds 1 to 21: how it is cut, 0 not at all, 1 into an
// upper and a lower half, 2 into a left and a right one; and which lists
// each half uses, 1 the first, 2 the second, 3 both.
@ _h4_b_kind i kind → i {
    ? <= kind 3 { ^ * 4 kind } {}
    // from 4 on in pairs, one for each way to cut (table 7-14)
    : i at * 2 / - kind 4 2
    ^ | | + 1 & kind 1 << ( __mb_digit `112212211323313233` at ) 2 << ( __mb_digit `112212211323313233` + at 1 ) 4
}

// A reference: its place in the list, -1 for one that is not there.
@ __mb_ref inout H4Work k inout H4Scene sc i at inout H4Bits b inout H4Cabac c i list i x i y → i {
    : i n ? == list 0 . sc refs0 . sc refs1
    ? == n 1 { ^ 0 } {}
    : i got ? . sc cabac ( _h4_bin_ref c ( _h4_mb_ref_beside k sc at list x y ) ) ? == n 2 ? ( _h4_flag b ) 0 1 ( _h4_ue b )
    ^ ? < got n got -1
}

// Which of the two neighbours refer further than to the first picture, by a
// reference of their own.
@ _h4_mb_ref_beside inout H4Work k inout H4Scene sc i at i list i x i y → i {
    : ~ i out 0
    : i qx >> x 1
    : i qy >> y 1
    : ~ i way 0
    ~ < way 2 {
        : b left == way 0
        : b inside ? left > qx 0 > qy 0
        ? | inside ? left . . k near left . . k near top {
            : i addr ? inside . k addr ? left - . k addr 1 - . k addr . sc w
            : i words ? inside at ? left - at H4_MOTION - at * H4_MOTION . sc w
            : i q ? left + * 2 qy ^^ qx 1 + * 2 ^^ qy 1 qx
            : i word # i ( slice_at [i32] . . sc r motion + + + words H4_REFS * list 4 q )
            : i kind ? inside . k kind ( _h4_mb_kind sc addr )
            ? & & >= word 0 > & word 31 0 == 0 & kind << H4_DIRECT8 q { = out + out + 1 way } {}
        } {}
        = way + way 1
    }
    ^ out
}

// How much the vectors to the left and above differed from their guesses,
// in x (`part` 0) or y.
@ _h4_mb_mvd_beside inout H4Work k inout H4Scene sc i list i x i y i part → i {
    : i base + + * . k seat 64 * list 32 part
    : i a ? > x 0 # i ( slice_at [u] . . sc m mvd + base * 2 - + * y 4 x 1 ) ? . . k near left # i ( slice_at [u] . . sc m mvd + - base 64 * 2 + * y 4 3 ) 0
    : i d ? > y 0 # i ( slice_at [u] . . sc m mvd + base * 2 + * - y 1 4 x ) ? . . k near top # i ( slice_at [u] . . sc m mvd + - base * 64 . sc w * 2 + 12 x ) 0
    ^ + a d
}

inline @ _h4_mb_size i v → i { : i a ? < v 0 - 0 v v ^ ? > a 100 100 a }

// Read the vector of the partition at (x, y) and write it down.
simd @ __mb_vector inout H4Work k inout H4Scene sc i at inout H4Bits b inout H4Cabac c i list i x i y i w i h i ref → v {
    : i32 guess ( _h4_guess . . sc r motion @ H4Spot { at * H4_MOTION . sc w . k near } list x y w h ref )
    : i dx ? . sc cabac ( _h4_bin_mvd c 40 ( _h4_mb_mvd_beside k sc list x y 0 ) ) ( _h4_se b )
    : i dy ? . sc cabac ( _h4_bin_mvd c 47 ( _h4_mb_mvd_beside k sc list x y 1 ) ) ( _h4_se b )
    ( _h4_set_mv . . sc r motion at list x y w h ( _h4_mv + ( _h4_mv_x guess ) dx + ( _h4_mv_y guess ) dy ) )
    ? . sc cabac {
        : i base + * . k seat 64 * list 32
        : ~ i j y
        ~ < j + y h {
            : ~ i i2 x
            ~ < i2 + x w {
                ( slice_put [u] . . sc m mvd + base * 2 + * j 4 i2 # u ( _h4_mb_size dx ) )
                ( slice_put [u] . . sc m mvd + + base * 2 + * j 4 i2 1 # u ( _h4_mb_size dy ) )
                = i2 + i2 1
            }
            = j + j 1
        }
    } {}
}

@ __mb_word inout H4Scene sc i list i ref → i32 {
    ? < ref 0 { ^ # i32 -1 } {}
    ^ # i32 + * 32 ( slice_at [i] ? == list 0 . . sc direct uids0 . . sc direct uids1 ref ) ref
}

// One or two partitions, each with a vector for the lists it uses.
simd @ __mb_halves inout H4Work k inout H4Scene sc i at inout H4Bits b inout H4Cabac c i cut i uses0 i uses1 → b {
    ? == cut 0 { = . k kind | . k kind H4_WHOLE } {}
    : i n ? == cut 0 1 2
    : i w ? == cut 2 2 4
    : i h ? == cut 1 2 4
    : ~ i list 0
    ~ < list 2 {
        : ~ i p 0
        ~ < p n {
            : i x ? == cut 2 * 2 p 0
            : i y ? == cut 1 * 2 p 0
            : ~ i ref -1
            ? != 0 & ? == p 0 uses0 uses1 + 1 list {
                = ref ( __mb_ref k sc at b c list x y )
                ? < ref 0 { ^ F } {}
            } {}
            ( _h4_set_ref . . sc r motion at list x y w h ( __mb_word sc list ref ) )
            = p + p 1
        }
        = list + list 1
    }
    = list 0
    ~ < list 2 {
        : ~ i p 0
        ~ < p n {
            : i x ? == cut 2 * 2 p 0
            : i y ? == cut 1 * 2 p 0
            ? != 0 & ? == p 0 uses0 uses1 + 1 list {
                : i ref & # i ( slice_at [i32] . . sc r motion + + + + at H4_REFS * list 4 >> x 1 y ) 31
                ( __mb_vector k sc at b c list x y w h ref )
            } { ( _h4_set_mv . . sc r motion at list x y w h # i32 0 ) }
            = p + p 1
        }
        = list + list 1
    }
    ( __mb_part k 0 0 w h )
    ? > n 1 { ( __mb_part k ? == cut 2 2 0 ? == cut 1 2 0 w h ) } {}
    ^ T
}

// Four quarters, each cut in its own way. `eight` comes out F when one of
// them has blocks smaller than itself, which rules out an 8 × 8 transform.
simd @ __mb_quarters inout H4Work k inout H4Scene sc i at inout H4Bits b inout H4Cabac c b first → i {
    // for each quarter: how it is cut (0 whole, 1 upper and lower, 2 left and
    // right, 3 four) and which lists it uses, 0 for one that is direct
    : ~ i cuts 0
    : ~ i uses 0
    : ~ i direct 0
    : ~ b eight T
    : ~ i q 0
    ~ < q 4 {
        ? == . sc kind H4_P {
            : i kind ? . sc cabac ( _h4_bin_p_part c ) ( _h4_ue b )
            ? > kind 3 { ^ -1 } {}
            = cuts | cuts << kind * q 4
            = uses | uses << 1 * q 4
            ? != kind 0 { = eight F } {}
        } {
            : i kind ? . sc cabac ( _h4_bin_b_part c ) ( _h4_ue b )
            ? > kind 12 { ^ -1 } {}
            ? == kind 0 {
                = direct | direct << 1 q
                ? ! . sc direct8 { = eight F } {}
            } {
                // cuts and lists of kinds 1 to 12 (table 7-18)
                = cuts | cuts << ( __mb_digit `000121212333` - kind 1 ) * q 4
                = uses | uses << ( __mb_digit `123112233123` - kind 1 ) * q 4
                ? > kind 3 { = eight F } {}
            }
        }
        = q + q 1
    }
    ? != direct 0 {
        = . k kind | . k kind * direct H4_DIRECT8
        ( __mb_direct k sc direct )
    } {}
    : ~ i list 0
    ~ < list 2 {
        = q 0
        ~ < q 4 {
            ? == 0 & >> direct q 1 {
                : i x * 2 & q 1
                : i y & q 2
                : ~ i ref -1
                ? != 0 & >> uses * q 4 + 1 list {
                    = ref ? first 0 ( __mb_ref k sc at b c list x y )
                    ? < ref 0 { ^ -1 } {}
                } {}
                ( _h4_set_ref . . sc r motion at list x y 2 2 ( __mb_word sc list ref ) )
            } {}
            = q + q 1
        }
        = list + list 1
    }
    = list 0
    ~ < list 2 {
        = q 0
        ~ < q 4 {
            ? == 0 & >> direct q 1 {
                : i x * 2 & q 1
                : i y & q 2
                : i cut & >> cuts * q 4 15
                : i w ? | == cut 2 == cut 3 1 2
                : i h ? | == cut 1 == cut 3 1 2
                : b used != 0 & >> uses * q 4 + 1 list
                ? ! used { ( _h4_set_mv . . sc r motion at list x y 2 2 # i32 0 ) } {}
                : i ref & # i ( slice_at [i32] . . sc r motion + + + at H4_REFS * list 4 q ) 31
                : ~ i j 0
                ~ < j 4 {
                    : i px + x & j 1
                    : i py + y >> j 1
                    // the blocks a partition begins at
                    ? & | == w 1 == 0 & j 1 | == h 1 == 0 & j 2 {
                        ? used { ( __mb_vector k sc at b c list px py w h ref ) } {}
                        ? == list 0 { ( __mb_part k px py w h ) } {}
                    } {}
                    = j + j 1
                }
            } {}
            = q + q 1
        }
        = list + list 1
    }
    ^ ? eight 1 0
}

inline @ __mb_digit s digits i at → i { ^ - ( slice_byte ( slice_of_str digits ) at ) 48 }

@ __mb_inter inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c i kind → b {
    : i at . k words
    ? . sc cabac { ( _h4_mb_fill . . sc m mvd * . k seat 64 64 0 ) } {}
    ( _h4_mb_fill . . sc m mode * . k seat 16 16 2 )
    = . k mode_chroma 0
    = . k kind 0
    : ~ b eight T
    ? == . sc kind H4_P {
        ? < kind 3 {
            ? ! ( __mb_halves k sc at b c kind 1 1 ) { ^ F } {}
        } {
            : i got ( __mb_quarters k sc at b c == kind 4 )
            ? < got 0 { ^ F } {}
            = eight == got 1
        }
    } {
        ? == kind 0 {
            = . k kind | H4_DIRECT * 15 H4_DIRECT8
            ( __mb_direct k sc 15 )
            = eight . sc direct8
        } {
            ? == kind 22 {
                : i got ( __mb_quarters k sc at b c F )
                ? < got 0 { ^ F } {}
                = eight == got 1
            } {
                : i how ( _h4_b_kind kind )
                ? ! ( __mb_halves k sc at b c & how 3 & >> how 2 3 & >> how 4 3 ) { ^ F } {}
            }
        }
    }
    ? eight { = . k kind | . k kind H4_QUARTERS } {}
    ? ! ( __mb_pattern k sc b c F ) { ^ F } {}
    ? & & . sc dct8 eight != 0 & . k cbp 15 {
        : b on ? . sc cabac != 0 ( _h4_bin c + 399 + ( _h4_mb_is sc . . k near left - . k addr 1 H4_DCT8 ) ( _h4_mb_is sc . . k near top - . k addr . sc w H4_DCT8 ) ) ( _h4_flag b )
        ? on { = . k kind | . k kind H4_DCT8 } {}
    } {}
    ? ! ( __mb_residual k sc b c ) { ^ F } {}
    ( _h4_mb_note k sc )
    ^ T
}

// ── The macroblock ──────────────────────────────────────────────────

// Read the macroblock the work was set on (_h4_begin). Answers what is left
// to do: 1 to make its samples, 2 to take them as they are from the bits,
// 0 when it is damaged.
@ _h4_mb inout H4Work k inout H4Scene sc inout H4Bits b inout H4Cabac c → i {
    : ~ i kind 0
    ? . sc cabac {
        ? == . sc kind H4_I {
            : i beside + ? & . . k near left == 0 & ( _h4_mb_kind sc ? . . k near left - . k addr 1 . k addr ) H4_NXN 1 0 ? & . . k near top == 0 & ( _h4_mb_kind sc ? . . k near top - . k addr . sc w . k addr ) H4_NXN 1 0
            = kind ( _h4_bin_intra_kind c beside )
        } {
            ? == . sc kind H4_P { = kind ( _h4_bin_p_kind c ) } {
                : i beside + ? & . . k near left == 0 & ( _h4_mb_kind sc ? . . k near left - . k addr 1 . k addr ) | H4_SKIP H4_DIRECT 1 0 ? & . . k near top == 0 & ( _h4_mb_kind sc ? . . k near top - . k addr . sc w . k addr ) | H4_SKIP H4_DIRECT 1 0
                = kind ( _h4_bin_b_kind c beside )
            }
        }
    } { = kind ( _h4_ue b ) }
    : i intra - kind ? == . sc kind H4_I 0 ? == . sc kind H4_P 5 23
    ? > intra 25 { ^ 0 } {}
    ? < intra 0 { ^ ? ( __mb_inter k sc b c kind ) 1 0 } {}
    ? < intra 25 { ^ ? ( __mb_intra k sc b c intra ) 1 0 } {}
    // raw samples
    ( _h4_mb_no_motion sc . k words )
    ? & . sc cabac != . sc kind H4_I { ( _h4_mb_fill . . sc m mvd * . k seat 64 64 0 ) } {}
    ( _h4_mb_fill . . sc m mode * . k seat 16 16 2 )
    ( _h4_mb_fill . . sc m count * . k seat 24 24 16 )
    ( slice_put [i32] . . sc m coded . k addr # i32 65535 )
    : i qp . k qp
    = . k kind H4_PCM
    = . k cbp + 47 1792
    = . k mode_chroma 0
    = . k qp 0
    ( _h4_mb_note k sc )
    = . k qp qp
    = . k qp_moved F
    ^ 2
}
