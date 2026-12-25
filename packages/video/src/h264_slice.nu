// packages/video/src/h264_slice.nu — slice headers (ITU-T H.264, 7.3.3).
//
// What a slice says of itself before its first macroblock: which picture it
// is of, which pictures it refers to and in what order, how their
// prediction is weighted, and what becomes of the pictures kept so far.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `err.nu`
$ `h264_bits.nu`
$ `h264_sets.nu`

: i H4_P 0
: i H4_B 1
: i H4_I 2

: H4Slice {
    i first  // the address of its first macroblock, in the order they are decoded in
    i kind  // H4_P, H4_B or H4_I
    i pps
    i ref_idc  // 0: nothing refers to this picture
    b idr
    i field  // 0: of a frame; 1 of a picture that is a top field alone, 2 a bottom one
    b pairs  // of a frame whose macroblocks come in pairs, each of them two rows or two fields
    i idr_id
    i frame_num
    i poc_lsb
    i delta_bottom
    i delta0  // delta_pic_order_cnt, for the counting types that have it
    i delta1
    i redundant
    b spatial  // direct_spatial_mv_pred_flag
    i refs0  // entries of the two reference lists in use
    i refs1
    // pairs of operation and value that put the lists in another order
    ( Vec i ) order0
    ( Vec i ) order1
    // explicit weights: of list l, entry r, component c a factor and an
    // offset at 2 · (3 · (32 l + r) + c); empty when there are none
    ( Vec i32 ) weights
    i luma_shift
    i chroma_shift
    // what happens to earlier pictures: triples of operation and operands
    ( Vec i ) marks
    b sliding  // …or the oldest one goes
    b long  // an IDR picture that is kept long-term
    i cabac_init
    i qp
    i deblock  // disable_deblocking_filter_idc: 1 off, 2 not across slices
    i alpha  // offsets into the filter's tables
    i beta
    i at  // the bit its macroblocks begin at
}

@ __hl_bad → !H4Slice VideoErr { ^ @ !H4Slice VideoErr { F ( vid_err_damaged `an H.264 slice header is damaged` ) } }

// ref_pic_list_modification() for one list. F when it is not one.
@ __hl_order inout H4Bits b ( Vec i ) out → b {
    ? ! ( _h4_flag b ) { ^ T } {}
    ~ T {
        : i op ( _h4_ue b )
        ? == op 3 { ^ T } {}
        // one operation an entry at most, and an entry is one of 32
        ? | > op 2 >= ( vec_len [i] out ) 66 { ^ F } {}
        ( vec_push [i] out op )
        ( vec_push [i] out ( _h4_ue b ) )
    }
    ^ F
}

@ __hl_small i v → b { ^ & >= v -128 <= v 127 }

@ __hl_weights inout H4Bits b inout H4Slice h i chroma → b {
    : ( Vec i32 ) w ( vec_zeroed [i32] 384 )
    = . h luma_shift ( _h4_ue b )
    ? != chroma 0 { = . h chroma_shift ( _h4_ue b ) } {}
    ? | > . h luma_shift 7 > . h chroma_shift 7 { ^ F } {}
    : ~ i l 0
    ~ < l ? == . h kind H4_B 2 1 {
        : ~ i r 0
        ~ < r ? == l 0 . h refs0 . h refs1 {
            : i at * 6 + * l 32 r
            ( vec_put [i32] w at # i32 << 1 . h luma_shift )
            ( vec_put [i32] w + at 2 # i32 << 1 . h chroma_shift )
            ( vec_put [i32] w + at 4 # i32 << 1 . h chroma_shift )
            : ~ i c 0
            ~ < c ? == chroma 0 1 3 {
                // one flag for luma, one for both chroma components
                ? | == c 2 ( _h4_flag b ) {
                    : i factor ( _h4_se b )
                    : i offset ( _h4_se b )
                    ? ! & ( __hl_small factor ) ( __hl_small offset ) { ^ F } {}
                    ( vec_put [i32] w + at * c 2 # i32 factor )
                    ( vec_put [i32] w + at + * c 2 1 # i32 offset )
                    = c + c 1
                } { = c ? == c 0 1 3 }
            }
            = r + r 1
        }
        = l + l 1
    }
    = . h weights w
    ^ T
}

@ __hl_marks inout H4Bits b inout H4Slice h → b {
    ? . h idr {
        : i _output ( _h4_u b 1 )
        = . h long ( _h4_flag b )
        ^ T
    } {}
    ? ! ( _h4_flag b ) { ^ T } {}
    = . h sliding F
    ~ T {
        : i op ( _h4_ue b )
        ? == op 0 { ^ T } {}
        ? | > op 6 > ( vec_len [i] . h marks ) 200 { ^ F } {}
        : i x ? | | == op 1 == op 3 | == op 2 | == op 4 == op 6 ( _h4_ue b ) 0
        : i y ? == op 3 ( _h4_ue b ) 0
        ( vec_push [i] . h marks op )
        ( vec_push [i] . h marks x )
        ( vec_push [i] . h marks y )
    }
    ^ F
}

// How many macroblocks the picture of slice `h` has.
@ _h4_slice_room H4Slice h H4Sps s → i { ^ / * . s mb_w . s mb_h ? == . h field 0 1 2 }

// Which picture set a slice uses: its header cannot be read further without
// it.
@ _h4_slice_pps H4Bits from → i {
    : ~ H4Bits b from
    : i _first ( _h4_ue b )
    : i _kind ( _h4_ue b )
    ^ ( _h4_ue b )
}

// The header of the slice in NAL unit `b`, whose first byte is read.
@ _h4_slice inout H4Bits b i ref_idc b idr H4Sps s H4Pps p → !H4Slice VideoErr {
    : i first ( _h4_ue b )
    : i said ( _h4_ue b )
    : i pps ( _h4_ue b )
    ? > said 9 { ^ ( __hl_bad ) } {}
    : i kind % said 5
    ? > kind H4_I { ^ @ !H4Slice VideoErr { F ( vid_err_unsupported `H.264 with switching slices (SP, SI) is not decoded here` ) } } {}
    : ~ H4Slice h @ H4Slice {
        first kind pps ref_idc idr 0 F 0 ( _h4_u b . s frame_num_bits ) 0 0 0 0 0 F
        . p refs0 . p refs1 ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i32] ) 0 0 ( vec_new [i] ) T F 0 0 0 0 0 0
    }
    ? ! . s frames_only {
        ? ( _h4_flag b ) { = . h field ? ( _h4_flag b ) 2 1 } { = . h pairs . s pairs }
    } {}
    ? . h pairs { = . h first * 2 first } {}
    ? >= . h first ( _h4_slice_room h s ) { ^ ( __hl_bad ) } {}
    ? idr { = . h idr_id ( _h4_ue b ) } {}
    ? == . s poc_type 0 {
        = . h poc_lsb ( _h4_u b . s poc_bits )
        ? & . p bottom_poc == . h field 0 { = . h delta_bottom ( _h4_se b ) } {}
    } {}
    ? & == . s poc_type 1 ! . s delta_always_zero {
        = . h delta0 ( _h4_se b )
        ? & . p bottom_poc == . h field 0 { = . h delta1 ( _h4_se b ) } {}
    } {}
    ? . p redundant { = . h redundant ( _h4_ue b ) } {}
    ? == kind H4_B { = . h spatial ( _h4_flag b ) } {}
    ? != kind H4_I {
        ? ( _h4_flag b ) {
            = . h refs0 + 1 ( _h4_ue b )
            ? == kind H4_B { = . h refs1 + 1 ( _h4_ue b ) } {}
        } {}
        // a field may refer to twice as many
        : i most ? == . h field 0 16 32
        ? | > . h refs0 most > . h refs1 most { ^ ( __hl_bad ) } {}
        ? ! ( __hl_order b . h order0 ) { ^ ( __hl_bad ) } {}
        ? == kind H4_B { ? ! ( __hl_order b . h order1 ) { ^ ( __hl_bad ) } {} } {}
    } {}
    ? != kind H4_B { = . h refs1 0 } {}
    ? == kind H4_I { = . h refs0 0 } {}
    ? | & . p weighted == kind H4_P & == . p bipred 1 == kind H4_B {
        ? ! ( __hl_weights b h . s chroma ) { ^ ( __hl_bad ) } {}
    } {}
    ? != ref_idc 0 { ? ! ( __hl_marks b h ) { ^ ( __hl_bad ) } {} } {}
    ? & . p cabac != kind H4_I {
        = . h cabac_init + 1 ( _h4_ue b )
        ? > . h cabac_init 3 { ^ ( __hl_bad ) } {}
    } {}
    = . h qp + . p qp ( _h4_se b )
    ? | < . h qp 0 > . h qp 51 { ^ ( __hl_bad ) } {}
    ? . p deblock_said {
        = . h deblock ( _h4_ue b )
        ? > . h deblock 2 { ^ ( __hl_bad ) } {}
        ? != . h deblock 1 {
            = . h alpha * 2 ( _h4_se b )
            = . h beta * 2 ( _h4_se b )
            ? | | < . h alpha -12 > . h alpha 12 | < . h beta -12 > . h beta 12 { ^ ( __hl_bad ) } {}
        } {}
    } {}
    ? ( _h4_short b ) { ^ ( __hl_bad ) } {}
    = . h at . b at
    ^ @ !H4Slice VideoErr { T h }
}
