// packages/video/src/ebml.nu — EBML, the elements a Matroska file is made
// of (RFC 8794).
//
// An element is an ID, a size and a body, often more elements. Both numbers
// say their own length by the zeros they begin with; the ID keeps its
// marker bit here, as everyone writes it (1A45DFA3). A size of all ones
// means "not known": the element ends where one begins that cannot be
// inside it.

$ `stdlib/core/vec.nu`
$ `source.nu`

: EbmlItem {
    i id  // 0: there is none
    i at
    i body
    i end  // where what holds it ends, when the size is not known
    b open  // the size is not known
}

@ __eb_none i end → EbmlItem { ^ @ EbmlItem { 0 end end end F } }

// The element at `off` inside [off, end). One that claims more than there is
// ends where its holder does.
@ _eb_item inout VidPager p %VidSource src i off i end → EbmlItem {
    ? >= off end { ^ ( __eb_none end ) } {}
    : i first ( vid_pager_u8 p src off )
    // an ID has one to four bytes
    ? < first 16 { ^ ( __eb_none end ) } {}
    : i n ? >= first 128 1 ? >= first 64 2 ? >= first 32 3 4
    : ~ i id first
    : ~ i k 1
    ~ < k n { = id | << id 8 ( vid_pager_u8 p src + off k ) = k + k 1 }
    : i at + off n
    ? >= at end { ^ ( __eb_none end ) } {}
    : EbmlNum size ( _eb_num p src at )
    ? == . size width 0 { ^ ( __eb_none end ) } {}
    : i body + at . size width
    ? > body end { ^ ( __eb_none end ) } {}
    : i left - end body
    ^ @ EbmlItem { id off body ? | . size all > . size value left end + body . size value . size all }
}

// A number of one to eight bytes that says its own length. `width` 0: it is
// not one. `all`: every bit is set.
: EbmlNum { i value i width b all }

@ _eb_num inout VidPager p %VidSource src i off → EbmlNum {
    : i first ( vid_pager_u8 p src off )
    ? == first 0 { ^ @ EbmlNum { 0 0 F } } {}
    : ~ i n 1
    ~ == 0 & first >> 256 n { = n + n 1 }
    : ~ i v & first - >> 256 n 1
    : ~ i k 1
    ~ < k n { = v | << v 8 ( vid_pager_u8 p src + off k ) = k + k 1 }
    ^ @ EbmlNum { v n == v - << 1 * 7 n 1 }
}

// An unsigned number: its element's whole body, eight bytes at most. One
// that does not fit in 63 bits is held at the end of the range.
@ _eb_uint inout VidPager p %VidSource src EbmlItem e → i {
    : i n - . e end . e body
    ? > n 8 { ^ 0 } {}
    : ~ i v 0
    : ~ i k 0
    ~ < k n { = v | << v 8 ( vid_pager_u8 p src + . e body k ) = k + k 1 }
    ^ ? < v 0 9223372036854775807 v
}

// A floating-point number of four or eight bytes, to the nearest whole one.
// What is not a number is 0, what is too large is held at 2^62.
@ _eb_float inout VidPager p %VidSource src EbmlItem e → i {
    : i n - . e end . e body
    : ~ i frac 0
    : ~ i power 0
    : ~ b minus F
    ? == n 4 {
        : i x ( vid_pager_u32be p src . e body )
        : i ex & >> x 23 255
        ? == ex 255 { ^ 0 } {}
        = frac | & x 8388607 ? == ex 0 0 8388608
        = power - ex 150
        = minus != 0 >> x 31
    } {
        ? != n 8 { ^ 0 } {}
        : i x ( vid_pager_u64be p src . e body )
        : i ex & >> x 52 2047
        ? == ex 2047 { ^ 0 } {}
        = frac | & x 4503599627370495 ? == ex 0 0 4503599627370496
        = power - ex 1075
        = minus < x 0
    }
    // frac has at most 53 bits
    : i v ? > power 9 4611686018427387904 ? >= power 0 << frac power ? < power -54 0 >> + frac << 1 - - 0 power 1 - 0 power
    ^ ? minus - 0 v v
}
