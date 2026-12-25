// packages/video/src/h264_sets.nu — sequence and picture parameter sets
// (ITU-T H.264, 7.3.2.1, 7.3.2.2 and annex E).
//
// Every number is checked against what the standard allows before it is
// kept, and a stream that needs what this decoder has not got is refused
// here, by name, before a picture is decoded.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `err.nu`
$ `timebase.nu`
$ `demux.nu`
$ `frame.nu`
$ `h264_bits.nu`

: H4Sps {
    i id
    i profile
    i level
    b constrained  // constraint_set3_flag
    i chroma  // 0 grey, 1 for 4:2:0
    i frame_num_bits
    i poc_type
    i poc_bits
    b delta_always_zero
    i delta_non_ref
    i delta_bottom  // offset_for_top_to_bottom_field
    ( Vec i ) delta_ref  // offset_for_ref_frame
    i refs  // max_num_ref_frames
    b gaps  // frame numbers may be left out on purpose
    i mb_w
    i mb_h
    b frames_only  // frame_mbs_only_flag
    b pairs  // mb_adaptive_frame_field_flag
    b direct8  // direct_8x8_inference_flag
    i crop_x  // the visible picture inside the coded one, in samples
    i crop_y
    i width
    i height
    i sar_num
    i sar_den
    VidColour colour
    i reorder  // pictures decoded before one that is shown first, -1 unsaid
    i buffered  // max_dec_frame_buffering, -1 when not said
    ( Vec u ) lists  // six of 16 and two of 64 weights, in raster order
    b flat  // all of them are 16
}

: H4Pps {
    i id
    i sps
    b cabac
    b bottom_poc  // bottom_field_pic_order_in_frame_present_flag
    i refs0  // default lengths of the reference lists
    i refs1
    b weighted
    i bipred  // weighted_bipred_idc
    i qp
    i cb_offset
    i cr_offset
    b deblock_said  // deblocking_filter_control_present_flag
    b intra_only_from_intra  // constrained_intra_pred_flag
    b redundant
    b dct8
    ( Vec u ) lists
}

// ── Scaling lists ───────────────────────────────────────────────────

// A table of n numbers, written out in the source.
@ _h4_ints i n sink [i xs → ( Vec i ) {
    : ( Vec i ) v ( vec_with_cap [i] n )
    ~ x xs { ( vec_push [i] v x ) }
    ^ v
}

// Zig-zag scans: where in the block, row after row, the k-th coefficient is.
@ _h4_zigzag4 → ( Vec i ) { ^ ( _h4_ints 16 [i | 0 1 4 8 5 2 3 6 9 12 13 10 7 11 14 15] ) }

@ _h4_zigzag8 → ( Vec i ) {
    ^ ( _h4_ints 64 [i |
    0 1 8 16 9 2 3 10 17 24 32 25 18 11 4 5
    12 19 26 33 40 48 41 34 27 20 13 6 7 14 21 28
    35 42 49 56 57 50 43 36 29 22 15 23 30 37 44 51
    58 59 52 45 38 31 39 46 53 60 61 54 47 55 62 63] )
}

// Tables 7-3 and 7-4: the weights a stream may ask for without sending them.
@ __hs_default4 b inter → ( Vec i ) {
    ^ ( _h4_ints 16 ? inter
    [i | 10 14 14 20 20 20 24 24 24 24 27 27 27 30 30 34]
    [i | 6 13 13 20 20 20 28 28 28 28 32 32 32 37 37 42] )
}

@ __hs_default8 b inter → ( Vec i ) {
    ^ ( _h4_ints 64 ? inter
    [i |
    9 13 13 15 13 15 17 17 17 17 19 19 19 19 19 21
    21 21 21 21 21 22 22 22 22 22 22 22 24 24 24 24
    24 24 24 24 25 25 25 25 25 25 25 27 27 27 27 27
    27 28 28 28 28 28 30 30 30 30 32 32 32 33 33 35]
    [i |
    6 10 10 13 11 13 16 16 16 16 18 18 18 18 18 23
    23 23 23 23 23 25 25 25 25 25 25 25 27 27 27 27
    27 27 27 27 29 29 29 29 29 29 29 31 31 31 31 31
    31 33 33 33 33 33 36 36 36 36 38 38 38 40 40 42] )
}

@ __hs_store ( Vec u ) lists i k ( Vec i ) scanned → v {
    : b small < k 6
    : ( Vec i ) scan ? small ( _h4_zigzag4 ) ( _h4_zigzag8 )
    : i at ? small * k 16 + 96 * - k 6 64
    : ~ i j 0
    ~ < j ? small 16 64 {
        ( vec_put [u] lists + at ( vec_at [i] scan j ) # u ( vec_at [i] scanned j ) )
        = j + j 1
    }
}

@ __hs_copy ( Vec u ) lists i k ( Vec u ) from i j → v {
    : b small < k 6
    : i n ? small 16 64
    : i a ? small * k 16 + 96 * - k 6 64
    : i c ? small * j 16 + 96 * - j 6 64
    : ~ i x 0
    ~ < x n { ( vec_put [u] lists + a x ( vec_at [u] from + c x ) ) = x + x 1 }
}

@ __hs_flat → ( Vec u ) {
    : ( Vec u ) v ( vec_with_cap [u] 224 )
    ~ < ( vec_len [u] v ) 224 { ( vec_push [u] v # u 16 ) }
    ^ v
}

// The lists of one parameter set. One that is not sent is the one before it
// of its kind; the first of each kind falls back to `behind`, or to the
// default where there is nothing behind (table 7-2).
@ __hs_lists inout H4Bits b i many ( Vec u ) behind b defaults → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] 224 )
    : ~ i k 0
    ~ < k 8 {
        : b small < k 6
        : b inter ? small >= k 3 == k 7
        : b first ? small | == k 0 == k 3 T
        : b sent & < k many ( _h4_flag b )
        ? ! sent {
            ? first {
                ? defaults { ( __hs_store out k ? small ( __hs_default4 inter ) ( __hs_default8 inter ) ) } { ( __hs_copy out k behind k ) }
            } { ( __hs_copy out k out - k 1 ) }
        } {
            : i n ? small 16 64
            : ( Vec i ) got ( vec_zeroed [i] n )
            : ~ i last 8
            : ~ i next 8
            : ~ b own T
            : ~ i j 0
            ~ < j n {
                ? != next 0 {
                    = next & + last ( _h4_se b ) 255
                    ? & == j 0 == next 0 { = own F } {}
                } {}
                ? != next 0 { = last next } {}
                ( vec_put [i] got j last )
                = j + j 1
            }
            ( __hs_store out k ? own got ? small ( __hs_default4 inter ) ( __hs_default8 inter ) )
        }
        = k + k 1
    }
    ^ out
}

// Macroblocks in a picture, and in all pictures a decoder holds, at the
// highest level there is (table A-1, level 6.2).
: i H4_MAX_BLOCKS 139264

: i H4_MAX_HELD 696320

// ── Sequence parameter set ──────────────────────────────────────────

@ __hs_no s m → !H4Sps VideoErr { ^ @ !H4Sps VideoErr { F ( vid_err_damaged m ) } }

@ __hs_not_here s m → !H4Sps VideoErr { ^ @ !H4Sps VideoErr { F ( vid_err_unsupported m ) } }

@ __hs_sar i code → VidTimebase {
    : ( Vec i ) t ( _h4_ints 34 [i | 1 1 1 1 12 11 10 11 16 11 40 33 24 11 20 11 32 11 80 33 18 11 15 11 64 33 160 99 4 3 3 2 2 1] )
    ? | < code 1 > code 16 { ^ @ VidTimebase { 1 1 } } {}
    ^ ( vid_timebase ( vec_at [i] t * code 2 ) ( vec_at [i] t + * code 2 1 ) )
}

@ __hs_hrd inout H4Bits b → v {
    : i n ( _h4_ue b )
    : i _scales ( _h4_u b 8 )
    : ~ i k 0
    ~ & <= k n < k 32 { : i _r ( _h4_ue b ) : i _s ( _h4_ue b ) : i _c ( _h4_u b 1 ) = k + k 1 }
    : i _lengths ( _h4_u b 20 )
}

// Annex E. What is wrong in here harms nobody's picture, so nothing is
// refused for it: a number out of range counts as not said.
@ __hs_vui inout H4Bits b inout H4Sps s → v {
    ? ( _h4_flag b ) {
        : i code ( _h4_u b 8 )
        : ~ VidTimebase shape ( __hs_sar code )
        ? == code 255 {
            : i w ( _h4_u b 16 )
            = shape ( vid_timebase w ( _h4_u b 16 ) )
        } {}
        = . s sar_num . shape num
        = . s sar_den . shape den
    } {}
    ? ( _h4_flag b ) { : i _overscan ( _h4_u b 1 ) } {}
    ? ( _h4_flag b ) {
        : i _format ( _h4_u b 3 )
        = . . s colour full ( _h4_flag b )
        ? ( _h4_flag b ) {
            = . . s colour primaries ( _h4_u b 8 )
            = . . s colour transfer ( _h4_u b 8 )
            = . . s colour matrix ( _h4_u b 8 )
        } {}
    } {}
    ? ( _h4_flag b ) { : i _top ( _h4_ue b ) : i _bottom ( _h4_ue b ) } {}
    ? ( _h4_flag b ) { : i _tick ( _h4_u b 32 ) : i _scale ( _h4_u b 32 ) : i _fixed ( _h4_u b 1 ) } {}
    : b nal ( _h4_flag b )
    ? nal { ( __hs_hrd b ) } {}
    : b vcl ( _h4_flag b )
    ? vcl { ( __hs_hrd b ) } {}
    ? | nal vcl { : i _low ( _h4_u b 1 ) } {}
    : i _struct ( _h4_u b 1 )
    ? ( _h4_flag b ) {
        : i _over ( _h4_u b 1 )
        : i _bytes ( _h4_ue b )
        : i _bits ( _h4_ue b )
        : i _across ( _h4_ue b )
        : i _down ( _h4_ue b )
        : i reorder ( _h4_ue b )
        : i buffered ( _h4_ue b )
        ? & ! ( _h4_short b ) <= reorder buffered {
            ? <= buffered 16 { = . s reorder reorder = . s buffered buffered } {}
        } {}
    } {}
}

@ _h4_sps inout H4Bits b → !H4Sps VideoErr {
    : i profile ( _h4_u b 8 )
    : i sets ( _h4_u b 8 )
    : i level ( _h4_u b 8 )
    : i id ( _h4_ue b )
    ? > id 31 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
    : ~ H4Sps s @ H4Sps {
        id profile level != 0 & sets 16 1 4 0 4 F 0 0 ( vec_new [i] ) 0 F 0 0 T F T 0 0 0 0 1 1
        ( vid_colour_unknown ) -1 -1 ( __hs_flat ) T
    }
    : b high | | == profile 100 == profile 110 | | == profile 122 == profile 244 | | == profile 44 == profile 118 | == profile 128 == profile 83
    ? high {
        = . s chroma ( _h4_ue b )
        ? > . s chroma 3 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
        ? > . s chroma 1 { ^ ( __hs_not_here ? == . s chroma 2 `H.264 with 4:2:2 chroma is not decoded here` `H.264 with 4:4:4 chroma is not decoded here` ) } {}
        : i luma ( _h4_ue b )
        : i chroma ( _h4_ue b )
        ? | > luma 6 > chroma 6 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
        ? | != luma 0 != chroma 0 { ^ ( __hs_not_here `H.264 with more than 8 bits a sample is not decoded here` ) } {}
        // qpprime_y_zero_transform_bypass_flag
        ? ( _h4_flag b ) { ^ ( __hs_not_here `lossless H.264 is not decoded here` ) } {}
        ? ( _h4_flag b ) {
            = . s flat F
            : ( Vec u ) none ( vec_new [u] )
            = . s lists ( __hs_lists b 8 none T )
        } {}
    } {
        ? & & != profile 66 != profile 77 != profile 88 { ^ ( __hs_not_here `H.264 of an unknown profile is not decoded here` ) } {}
    }
    : i fn ( _h4_ue b )
    = . s poc_type ( _h4_ue b )
    ? | > fn 12 > . s poc_type 2 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
    = . s frame_num_bits + fn 4
    ? == . s poc_type 0 {
        : i n ( _h4_ue b )
        ? > n 12 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
        = . s poc_bits + n 4
    } {}
    ? == . s poc_type 1 {
        = . s delta_always_zero ( _h4_flag b )
        = . s delta_non_ref ( _h4_se b )
        = . s delta_bottom ( _h4_se b )
        : i n ( _h4_ue b )
        ? > n 255 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
        : ~ i k 0
        ~ < k n { ( vec_push [i] . s delta_ref ( _h4_se b ) ) = k + k 1 }
    } {}
    = . s refs ( _h4_ue b )
    ? > . s refs 16 { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
    = . s gaps ( _h4_flag b )
    : i w + 1 ( _h4_ue b )
    : i units + 1 ( _h4_ue b )
    ? | > w 4096 > units 4096 { ^ @ !H4Sps VideoErr { F ( vid_err_limit `the H.264 picture is too large` ) } } {}
    = . s frames_only ( _h4_flag b )
    ? ! . s frames_only { = . s pairs ( _h4_flag b ) } {}
    : i h ? . s frames_only units * units 2
    ? | ! ( vid_size_ok * w 16 * h 16 ) > * w h H4_MAX_BLOCKS { ^ @ !H4Sps VideoErr { F ( vid_err_limit `the H.264 picture is too large` ) } } {}
    // so a few bytes cannot ask for more memory than any real video needs
    ? > * * w h . s refs H4_MAX_HELD { ^ @ !H4Sps VideoErr { F ( vid_err_limit `the H.264 stream asks for more pictures than any level allows` ) } } {}
    = . s mb_w w
    = . s mb_h h
    // it has to be set where there are fields
    = . s direct8 | ( _h4_flag b ) ! . s frames_only
    = . s width * w 16
    = . s height * h 16
    ? ( _h4_flag b ) {
        : i step_x ? == . s chroma 0 1 2
        : i step_y * ? == . s chroma 0 1 2 ? . s frames_only 1 2
        : i left * step_x ( _h4_ue b )
        : i right * step_x ( _h4_ue b )
        : i top * step_y ( _h4_ue b )
        : i bottom * step_y ( _h4_ue b )
        ? | >= + left right . s width >= + top bottom . s height { ^ ( __hs_no `an H.264 sequence header is damaged` ) } {}
        = . s crop_x left
        = . s crop_y top
        = . s width - . s width + left right
        = . s height - . s height + top bottom
    } {}
    : b more ( _h4_flag b )
    ? ( _h4_short b ) { ^ ( __hs_no `an H.264 sequence header is cut short` ) } {}
    ? more { ( __hs_vui b s ) } {}
    ^ @ !H4Sps VideoErr { T s }
}

// ── Picture parameter set ───────────────────────────────────────────

@ __hs_bad_pps → !H4Pps VideoErr { ^ @ !H4Pps VideoErr { F ( vid_err_damaged `an H.264 picture header is damaged` ) } }

// Its own id and the sequence set it belongs to come first: the rest cannot
// be read without that set.
@ _h4_pps inout H4Bits b i id i sps_id H4Sps s → !H4Pps VideoErr {
    : b cabac ( _h4_flag b )
    : b bottom ( _h4_flag b )
    : i groups ( _h4_ue b )
    ? != groups 0 {
        ? > groups 7 { ^ ( __hs_bad_pps ) } {}
        ^ @ !H4Pps VideoErr { F ( vid_err_unsupported `H.264 with slice groups (FMO) is not decoded here` ) }
    } {}
    : i r0 + 1 ( _h4_ue b )
    : i r1 + 1 ( _h4_ue b )
    ? | > r0 32 > r1 32 { ^ ( __hs_bad_pps ) } {}
    : b weighted ( _h4_flag b )
    : i bipred ( _h4_u b 2 )
    : i qp + 26 ( _h4_se b )
    : i _qs ( _h4_se b )
    : i cb ( _h4_se b )
    ? | > bipred 2 | | < qp 0 > qp 51 | < cb -12 > cb 12 { ^ ( __hs_bad_pps ) } {}
    : b control ( _h4_flag b )
    : b constrained ( _h4_flag b )
    : b redundant ( _h4_flag b )
    : ~ H4Pps p @ H4Pps { id sps_id cabac bottom r0 r1 weighted bipred qp cb cb control constrained redundant F ( vec_clone [u] . s lists ) }
    ? ( _h4_short b ) { ^ ( __hs_bad_pps ) } {}
    ? ( _h4_more b ) {
        = . p dct8 ( _h4_flag b )
        ? ( _h4_flag b ) { = . p lists ( __hs_lists b ? . p dct8 8 6 . s lists . s flat ) } {}
        = . p cr_offset ( _h4_se b )
        ? | | < . p cr_offset -12 > . p cr_offset 12 ( _h4_short b ) { ^ ( __hs_bad_pps ) } {}
    } {}
    ^ @ !H4Pps VideoErr { T p }
}
