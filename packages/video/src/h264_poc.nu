// packages/video/src/h264_poc.nu — picture order counts (ITU-T H.264,
// 8.2.1): when a picture is shown, relative to the others.

$ `stdlib/core/vec.nu`
$ `h264_sets.nu`
$ `h264_slice.nu`

// What is carried from one picture to the next.
: H4PocState {
    i msb  // of the last picture that others refer to
    i lsb
    i frame_num  // of the last picture
    i offset  // how often frame_num has wrapped, in frame numbers
}

@ _h4_poc_start → H4PocState { ^ @ H4PocState { 0 0 0 0 } }

// The counts of a picture's two fields. It is shown at the lower one. A picture
// that is one field alone has its count in both.
: H4Poc { i top i bottom }

@ _h4_poc_of H4Poc p → i { ^ ? < . p bottom . p top . p bottom . p top }

@ __hp_by_lsb H4Sps s H4Slice h inout H4PocState st → H4Poc {
    ? . h idr { = . st msb 0 = . st lsb 0 } {}
    : i max << 1 . s poc_bits
    : i half >> max 1
    : i lsb . h poc_lsb
    : i msb ? & < lsb . st lsb >= - . st lsb lsb half + . st msb max ? & > lsb . st lsb > - lsb . st lsb half - . st msb max . st msb
    ? != . h ref_idc 0 { = . st msb msb = . st lsb lsb } {}
    // (of one field alone there is no difference)
    ^ @ H4Poc { + msb lsb + + msb lsb . h delta_bottom }
}

@ __hp_by_cycle H4Sps s H4Slice h i offset → H4Poc {
    : i n ( vec_len [i] . s delta_ref )
    : ~ i abs ? > n 0 + offset . h frame_num 0
    ? & == . h ref_idc 0 > abs 0 { = abs - abs 1 } {}
    : ~ i want 0
    ? > abs 0 {
        : ~ i cycle 0
        ~ d . s delta_ref { = cycle + cycle d }
        : i whole / - abs 1 n
        : i within % - abs 1 n
        = want * whole cycle
        : ~ i k 0
        ~ <= k within { = want + want ( vec_at [i] . s delta_ref k ) = k + k 1 }
    } {}
    ? == . h ref_idc 0 { = want + want . s delta_non_ref } {}
    ? == . h field 2 {
        : i only + + want . s delta_bottom . h delta0
        ^ @ H4Poc { only only }
    } {}
    : i top + want . h delta0
    ? == . h field 1 { ^ @ H4Poc { top top } } {}
    // offset_for_top_to_bottom_field and the slice's second difference
    ^ @ H4Poc { top + + top . s delta_bottom . h delta1 }
}

// The counts of the picture `h` begins.
@ _h4_poc H4Sps s H4Slice h inout H4PocState st → H4Poc {
    ? == . s poc_type 0 { ^ ( __hp_by_lsb s h st ) } {}
    : i offset ? . h idr 0 ? > . st frame_num . h frame_num + . st offset << 1 . s frame_num_bits . st offset
    = . st offset offset
    = . st frame_num . h frame_num
    ? == . s poc_type 1 { ^ ( __hp_by_cycle s h offset ) } {}
    // two a picture in decoding order, one less where nothing refers to it
    : i twice ? . h idr 0 - * 2 + offset . h frame_num ? == . h ref_idc 0 1 0
    ^ @ H4Poc { twice twice }
}

// After a picture that cleared everything before it (operation 5), its own
// counts begin again at 0 too.
@ _h4_poc_cleared inout H4PocState st H4Poc p → H4Poc {
    : i low ( _h4_poc_of p )
    = . st msb 0
    = . st lsb - . p top low
    = . st frame_num 0
    = . st offset 0
    ^ @ H4Poc { - . p top low - . p bottom low }
}

// How far a vector to the first picture is stretched on the way to `now`
// when it spans from one to the other (8.4.1.2.3); -10000 when it is not.
@ _h4_stretch i now i poc0 i poc1 b long → i {
    : i td ( __hq_hold - poc1 poc0 128 127 )
    ? | long == td 0 { ^ -10000 } {}
    : i tb ( __hq_hold - now poc0 128 127 )
    : i half / td 2
    : i tx / + 16384 ? < half 0 - 0 half half td
    ^ ( __hq_hold >> + * tb tx 32 6 1024 1023 )
}

inline @ __hq_hold i v i low i high → i { ^ ? < v - 0 low - 0 low ? > v high high v }
