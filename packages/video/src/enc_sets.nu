// packages/video/src/enc_sets.nu — what a stream says of itself, written:
// parameter sets, slice headers, NAL units and the setup record MP4 keeps
// (ITU-T H.264, 7.3; ISO/IEC 14496-15).

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `h264_slice.nu`

// ── Bits ────────────────────────────────────────────────────────────

: E4Bits { ( Vec u ) out i word i n }

@ _e4_bits → E4Bits { ^ @ E4Bits { ( vec_new [u] ) 0 0 } }

// The lowest `n` bits of `v`, 32 at most.
@ _e4_u inout E4Bits b i v i n → v {
    = . b word | << . b word n & v - << 1 n 1
    = . b n + . b n n
    ~ >= . b n 8 {
        = . b n - . b n 8
        ( vec_push [u] . b out # u >> . b word . b n )
    }
    = . b word & . b word 255
}

@ _e4_flag inout E4Bits b b on → v { ( _e4_u b ? on 1 0 1 ) }

@ _e4_ue inout E4Bits b i v → v {
    : i bits - 64 ( nurl_clz # u64 + v 1 )
    ( _e4_u b 0 - bits 1 )
    ( _e4_u b + v 1 bits )
}

@ _e4_se inout E4Bits b i v → v { ( _e4_ue b ? > v 0 - * 2 v 1 * -2 v ) }

// The stop bit, and zeros up to a whole byte.
@ _e4_stop inout E4Bits b → v {
    ( _e4_u b 1 1 )
    ? > . b n 0 { ( _e4_u b 0 - 8 . b n ) } {}
}

// A NAL unit of `len` bytes of `data`: no run of zeros in it looks like the
// start of another one, and none is at its end.
@ _e4_nal i head ( Slice u ) data i len → ( Vec u ) {
    : ~ i n len
    ~ & > n 0 == 0 ( slice_byte data - n 1 ) { = n - n 1 }
    : ( Vec u ) out ( vec_with_cap [u] + + n 16 / n 64 )
    ( vec_push [u] out # u head )
    : ~ i from 0
    : ~ i k 2
    // (of three bytes in a row the last alone rules out most places)
    ~ < k n {
        ? > ( slice_byte data k ) 3 { = k + k 3 } {
            ? & == 0 ( slice_byte data - k 1 ) == 0 ( slice_byte data - k 2 ) {
                ( bytes_extend_slice out ( slice_window [u] data from - k from ) )
                ( vec_push [u] out # u 3 )
                = from k
                = k + k 2
            } { = k + k 1 }
        }
    }
    ( bytes_extend_slice out ( slice_window [u] data from - n from ) )
    ^ out
}

@ __es_nal i head E4Bits b → ( Vec u ) { ^ ( _e4_nal head ( slice_from_vec [u] . b out ) ( vec_len [u] . b out ) ) }

// ── The stream ──────────────────────────────────────────────────────

// Bits of the counters in slice headers. A closed group is no longer than
// they can count.
: i E4_NUM_BITS 9

: i E4_POC_BITS 10

// What stays the same through a stream.
: E4Shape {
    i width  // of the picture shown
    i height
    i w  // …and of the coded one, in macroblocks
    i h
    i num  // pictures a second: num / den
    i den
    i refs  // pictures kept to refer to
    i reorder  // pictures at most that are coded before one shown first
}

// Table A-1: the lowest level that allows such pictures at such a rate, but at least
// 3.1: below it vectors may not point 500 rows up or down (_e4_room), and bits are few.
@ __es_level E4Shape s → i {
    : ( Vec i ) most ( _e4_levels )
    : i size * . s w . s h
    : i rate / * size . s num . s den
    : ~ i k 28
    ~ < k - ( vec_len [i] most ) 4 {
        : i sized ( vec_at [i] most + k 1 )
        ? & & & <= size sized <= rate ( vec_at [i] most + k 2 ) <= * size . s refs ( vec_at [i] most + k 3 )
        & <= * . s w . s w * 8 sized <= * . s h . s h * 8 sized { ^ ( vec_at [i] most k ) } {}
        = k + k 4
    }
    ^ ( vec_at [i] most k )
}

// Level, macroblocks a picture, a second, and in the buffer of pictures.
@ _e4_levels → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    : [i all [i |
    10 99 1485 396 11 396 3000 900 12 396 6000 2376 20 396 11880 2376 21 792 19800 4752 22 1620 20250 8100 30 1620 40500 8100 31 3600 108000 18000
    32 5120 216000 20480 40 8192 245760 32768 42 8704 522240 34816 50 22080 589824 110400 51 36864 983040 184320 52 36864 2073600 184320
    60 139264 4177920 696320 61 139264 8355840 696320 62 139264 16711680 696320]
    ~ x all { ( vec_push [i] v x ) }
    ^ v
}

@ _e4_sps E4Shape s → ( Vec u ) {
    : ~ E4Bits b ( _e4_bits )
    ( _e4_u b 100 8 ) ( _e4_u b 0 8 ) ( _e4_u b ( __es_level s ) 8 )
    ( _e4_ue b 0 )
    ( _e4_ue b 1 ) ( _e4_ue b 0 ) ( _e4_ue b 0 )  // 4:2:0, 8 bits
    ( _e4_flag b F ) ( _e4_flag b F )
    ( _e4_ue b - E4_NUM_BITS 4 )
    ( _e4_ue b 0 ) ( _e4_ue b - E4_POC_BITS 4 )
    ( _e4_ue b . s refs ) ( _e4_flag b F )
    ( _e4_ue b - . s w 1 ) ( _e4_ue b - . s h 1 )
    ( _e4_flag b T ) ( _e4_flag b T )  // whole frames; motion in between by quarters
    : i right / - * 16 . s w . s width 2
    : i below / - * 16 . s h . s height 2
    : b crop | > right 0 > below 0
    ( _e4_flag b crop )
    ? crop { ( _e4_ue b 0 ) ( _e4_ue b right ) ( _e4_ue b 0 ) ( _e4_ue b below ) } {}
    // how it is to be shown: BT.709 in the limited range, so many a second
    ( _e4_flag b T )
    ( _e4_flag b T ) ( _e4_u b 1 8 )  // square samples
    ( _e4_flag b F )
    ( _e4_flag b T ) ( _e4_u b 5 3 ) ( _e4_flag b F ) ( _e4_flag b T )
    ( _e4_u b 1 8 ) ( _e4_u b 1 8 ) ( _e4_u b 1 8 )
    ( _e4_flag b T ) ( _e4_ue b 0 ) ( _e4_ue b 0 )  // chroma lies beside the left column
    ( _e4_flag b T ) ( _e4_u b . s den 32 ) ( _e4_u b * 2 . s num 32 ) ( _e4_flag b T )
    ( _e4_flag b F ) ( _e4_flag b F )
    ( _e4_flag b F )
    ( _e4_flag b T ) ( _e4_flag b T ) ( _e4_ue b 0 ) ( _e4_ue b 0 ) ( _e4_ue b 13 ) ( _e4_ue b 11 )
    ( _e4_ue b . s reorder ) ( _e4_ue b . s refs )
    ( _e4_stop b )
    ^ ( __es_nal 103 b )
}

// The quantiser a picture parameter set names, which slices differ from.
: i E4_PPS_QP 26

@ _e4_pps → ( Vec u ) {
    : ~ E4Bits b ( _e4_bits )
    ( _e4_ue b 0 ) ( _e4_ue b 0 )
    ( _e4_flag b T ) ( _e4_flag b F )  // arithmetic coding
    ( _e4_ue b 0 )
    ( _e4_ue b 0 ) ( _e4_ue b 0 )
    // P slices may weight their pictures; B slices by distance
    ( _e4_flag b T ) ( _e4_u b 2 2 )
    ( _e4_se b - E4_PPS_QP 26 ) ( _e4_se b 0 ) ( _e4_se b 0 )
    ( _e4_flag b T ) ( _e4_flag b F ) ( _e4_flag b F )
    ( _e4_flag b T ) ( _e4_flag b F ) ( _e4_se b 0 )  // 8 × 8 transform
    ( _e4_stop b )
    ^ ( __es_nal 104 b )
}

// The avcC box's content.
@ _e4_setup ( Vec u ) sps ( Vec u ) pps → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    ( vec_push [u] v 1 )
    ( bytes_extend_slice v ( slice_window [u] ( slice_from_vec [u] sps ) 1 3 ) )
    ( vec_push [u] v 255 ) ( vec_push [u] v 225 )
    ( bytes_push_u16_be v # u16 ( vec_len [u] sps ) ) ( bytes_extend_bytes v sps )
    ( vec_push [u] v 1 )
    ( bytes_push_u16_be v # u16 ( vec_len [u] pps ) ) ( bytes_extend_bytes v pps )
    ( vec_push [u] v 253 ) ( vec_push [u] v 248 ) ( vec_push [u] v 248 ) ( vec_push [u] v 0 )
    ^ v
}

// ── A slice ─────────────────────────────────────────────────────────

// How the first picture of a P slice's list is weighted: over 2^shift, an
// offset for luma and the two chroma planes each. `on` F: not at all.
: E4Weight { b on i shift i luma i luma_add i cb i cb_add i cr i cr_add }

@ _e4_no_weight → E4Weight { ^ @ E4Weight { F 0 1 0 1 0 1 0 } }

: E4Head {
    i kind  // H4_P, H4_B or H4_I
    b idr
    i idr_id
    b kept  // later pictures refer to it
    i num  // frame_num
    i poc
    i refs0
    i refs1
    ( Vec i ) order0  // how far back in frame_num each entry is, where the list is not the first one
    E4Weight weight  // of entry 0
    i qp
}

@ __es_weight inout E4Bits b E4Head h → v {
    : E4Weight w . h weight
    ( _e4_ue b . w shift ) ( _e4_ue b . w shift )
    : b luma & . w on | != . w luma << 1 . w shift != . w luma_add 0
    : b chroma & . w on | | != . w cb << 1 . w shift != . w cr << 1 . w shift | != . w cb_add 0 != . w cr_add 0
    ( _e4_flag b luma )
    ? luma { ( _e4_se b . w luma ) ( _e4_se b . w luma_add ) } {}
    ( _e4_flag b chroma )
    ? chroma { ( _e4_se b . w cb ) ( _e4_se b . w cb_add ) ( _e4_se b . w cr ) ( _e4_se b . w cr_add ) } {}
    : ~ i k 1
    ~ < k . h refs0 { ( _e4_flag b F ) ( _e4_flag b F ) = k + k 1 }
}

// The header, up to the whole byte where the macroblocks begin. The unit's
// first byte is _e4_slice_head's.
@ _e4_slice E4Head h → ( Vec u ) {
    : ~ E4Bits b ( _e4_bits )
    ( _e4_ue b 0 ) ( _e4_ue b + 5 . h kind ) ( _e4_ue b 0 )
    ( _e4_u b . h num E4_NUM_BITS )
    ? . h idr { ( _e4_ue b . h idr_id ) } {}
    ( _e4_u b . h poc E4_POC_BITS )
    ? == . h kind H4_B { ( _e4_flag b T ) } {}  // direct motion from the neighbours
    ? != . h kind H4_I {
        ( _e4_flag b T ) ( _e4_ue b - . h refs0 1 )
        ? == . h kind H4_B { ( _e4_ue b - . h refs1 1 ) } {}
        : b other > ( vec_len [i] . h order0 ) 0
        ( _e4_flag b other )
        ? other {
            : ~ i at 0
            ~ back . h order0 {
                // each is said by its distance from the one before
                : i step - back at
                ? > step 0 { ( _e4_ue b 0 ) ( _e4_ue b - step 1 ) } { ( _e4_ue b 1 ) ( _e4_ue b - -1 step ) }
                = at back
            }
            ( _e4_ue b 3 )
        } {}
        ? == . h kind H4_B { ( _e4_flag b F ) } {}
    } {}
    ? == . h kind H4_P { ( __es_weight b h ) } {}
    ? . h kept { ? . h idr { ( _e4_flag b F ) ( _e4_flag b F ) } { ( _e4_flag b F ) } } {}
    ? != . h kind H4_I { ( _e4_ue b 0 ) } {}
    ( _e4_se b - . h qp E4_PPS_QP )
    ( _e4_ue b 0 ) ( _e4_se b 0 ) ( _e4_se b 0 )
    ~ > . b n 0 { ( _e4_u b 1 1 ) }
    ^ . b out
}

@ _e4_slice_head E4Head h → i { ^ ? . h idr 101 ? ! . h kept 1 ? == . h kind H4_I 97 65 }
