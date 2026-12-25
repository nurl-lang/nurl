// packages/video/src/h264_syntax.nu — the pieces a macroblock is described
// with, arithmetic-coded (ITU-T H.264, 9.3.2 and 9.3.3.1).
//
// Each reads one syntax element. `beside` arguments count how many of the two
// neighbours, left and above, have the property the element's context asks
// for, the one above twice where they count apart. The kinds of macroblock
// come out numbered as they are in the other entropy coding, so the parser
// (h264_mb.nu) has one set of numbers.

$ `h264_cabac.nu`

// An intra macroblock inside an I slice (tables 9-36): 0 for 4 × 4 or 8 × 8,
// 25 for raw samples, the 24 between for 16 × 16.
@ _h4_bin_intra_kind inout H4Cabac c i beside → i {
    ? == 0 ( _h4_bin c + 3 beside ) { ^ 0 } {}
    ^ ( __hx_intra c 5 1 )
}

// The same behind a prefix of a P (`base` 17) or B slice (32).
@ __hx_intra_among inout H4Cabac c i base → i {
    ? == 0 ( _h4_bin c base ) { ^ 0 } {}
    ^ ( __hx_intra c base 0 )
}

@ __hx_intra inout H4Cabac c i base i own → i {
    ? ( _h4_final c ) { ^ 25 } {}
    : ~ i kind + 1 * 12 ( _h4_bin c + base 1 )
    ? != 0 ( _h4_bin c + base 2 ) { = kind + + kind 4 * 4 ( _h4_bin c + + base 2 own ) } {}
    = kind + kind * 2 ( _h4_bin c + + base 3 own )
    ^ + kind ( _h4_bin c + + base 3 * 2 own )
}

// Of a P slice: 0 to 3, from 5 on intra.
@ _h4_bin_p_kind inout H4Cabac c → i {
    ? != 0 ( _h4_bin c 14 ) { ^ + 5 ( __hx_intra_among c 17 ) } {}
    ? == 0 ( _h4_bin c 15 ) { ^ * 3 ( _h4_bin c 16 ) } {}
    ^ - 2 ( _h4_bin c 17 )
}

// Of a B slice: 0 to 22, from 23 on intra.
@ _h4_bin_b_kind inout H4Cabac c i beside → i {
    ? == 0 ( _h4_bin c + 27 beside ) { ^ 0 } {}
    ? == 0 ( _h4_bin c 30 ) { ^ + 1 ( _h4_bin c 32 ) } {}
    : ~ i bits ( _h4_bin c 31 )
    : ~ i k 0
    ~ < k 3 { = bits | << bits 1 ( _h4_bin c 32 ) = k + k 1 }
    ? < bits 8 { ^ + bits 3 } {}
    ? == bits 13 { ^ + 23 ( __hx_intra_among c 32 ) } {}
    ? == bits 14 { ^ 11 } {}
    ? == bits 15 { ^ 22 } {}
    ^ - | << bits 1 ( _h4_bin c 32 ) 4
}

@ _h4_bin_p_part inout H4Cabac c → i {
    ? != 0 ( _h4_bin c 21 ) { ^ 0 } {}
    ? == 0 ( _h4_bin c 22 ) { ^ 1 } {}
    ^ ? != 0 ( _h4_bin c 23 ) 2 3
}

@ _h4_bin_b_part inout H4Cabac c → i {
    ? == 0 ( _h4_bin c 36 ) { ^ 0 } {}
    ? == 0 ( _h4_bin c 37 ) { ^ + 1 ( _h4_bin c 39 ) } {}
    : ~ i kind 3
    ? != 0 ( _h4_bin c 38 ) {
        ? != 0 ( _h4_bin c 39 ) { ^ + 11 ( _h4_bin c 39 ) } {}
        = kind 7
    } {}
    = kind + kind * 2 ( _h4_bin c 39 )
    ^ + kind ( _h4_bin c 39 )
}

// A place in a reference list, 32 for one that is out of range.
@ _h4_bin_ref inout H4Cabac c i beside → i {
    : ~ i ctx beside
    : ~ i ref 0
    ~ != 0 ( _h4_bin c + 54 ctx ) {
        = ref + ref 1
        = ctx + >> ctx 2 4
        ? >= ref 32 { ^ 32 } {}
    }
    ^ ref
}

// One component of a vector's difference; `base` 40 for x, 47 for y. `sum` is
// how large it was beside.
@ _h4_bin_mvd inout H4Cabac c i base i sum → i {
    ? == 0 ( _h4_bin c + base ? < sum 3 0 ? > sum 32 2 1 ) { ^ 0 } {}
    : ~ i v 1
    : ~ i ctx 3
    ~ & < v 9 != 0 ( _h4_bin c + base ctx ) {
        ? < ctx 6 { = ctx + ctx 1 } {}
        = v + v 1
    }
    ? >= v 9 {
        : ~ i k 3
        ~ & < k 24 != 0 ( _h4_bypass c ) { = v + v << 1 k = k + k 1 }
        ~ > k 0 { = k - k 1 = v + v << ( _h4_bypass c ) k }
    } {}
    ^ ? != 0 ( _h4_bypass c ) - 0 v v
}

// -1 when the direction is the guessed one, else which of the others.
@ _h4_bin_direction inout H4Cabac c → i {
    ? != 0 ( _h4_bin c 68 ) { ^ -1 } {}
    : i a ( _h4_bin c 69 )
    : i b ( _h4_bin c 69 )
    ^ | | a << b 1 << ( _h4_bin c 69 ) 2
}

@ _h4_bin_chroma_mode inout H4Cabac c i beside → i {
    ? == 0 ( _h4_bin c + 64 beside ) { ^ 0 } {}
    ? == 0 ( _h4_bin c 67 ) { ^ 1 } {}
    ^ + 2 ( _h4_bin c 67 )
}

// coded_block_pattern: four bits for the luma quarters, then 0 to 2 for
// chroma. `left` and `top` are the neighbours' own, all quarters set where
// there is none.
@ _h4_bin_cbp inout H4Cabac c i left i top b chroma → i {
    : i b0 ( _h4_bin c + 73 + ? == 0 & left 2 1 0 ? == 0 & top 4 2 0 )
    : i b1 ( _h4_bin c + 73 + - 1 b0 ? == 0 & top 8 2 0 )
    : i b2 ( _h4_bin c + 73 + ? == 0 & left 8 1 0 * 2 - 1 b0 )
    : i b3 ( _h4_bin c + 73 + - 1 b2 * 2 - 1 b1 )
    : i luma | | | b0 << b1 1 << b2 2 << b3 3
    ? ! chroma { ^ luma } {}
    : i l & >> left 4 3
    : i t & >> top 4 3
    ? == 0 ( _h4_bin c + 77 + ? > l 0 1 0 ? > t 0 2 0 ) { ^ luma } {}
    ^ | luma << + 1 ( _h4_bin c + 81 + ? == l 2 1 0 ? == t 2 2 0 ) 4
}

// The change of the quantiser; 1000 for one that is out of range. `before`:
// the macroblock before changed it.
@ _h4_bin_qp inout H4Cabac c b before → i {
    : ~ i ctx ? before 1 0
    : ~ i v 0
    ~ != 0 ( _h4_bin c + 60 ctx ) {
        = ctx + 2 >> ctx 1
        = v + v 1
        ? > v 102 { ^ 1000 } {}
    }
    ^ ? == 0 & v 1 - 0 >> v 1 >> + v 1 1
}
