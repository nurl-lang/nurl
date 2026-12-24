// packages/video/src/mp4_box.nu — the boxes an MP4 or QuickTime file is
// made of, and the tables some of them hold.
//
// A box is a size, a four-character name and a body, often more boxes. All
// numbers are big-endian. A size of 1 means a 64-bit one follows the name, a
// size of 0 that the box runs to the end of what holds it.

$ `stdlib/core/vec.nu`
$ `source.nu`

: Mp4Box { i name i at i body i end }

// The box at `off` inside [off, end); `name` 0 when there is none. A box
// that claims more than there is ends where its holder does: the data of a
// file cut short is still good up to there.
@ _mp4_box inout VidPager p %VidSource src i off i end → Mp4Box {
    ? > + off 8 end { ^ @ Mp4Box { 0 end end end } } {}
    : i small ( vid_pager_u32be p src off )
    : i name ( vid_pager_u32be p src + off 4 )
    : ~ i head 8
    : ~ i size small
    ? == small 1 {
        ? > + off 16 end { ^ @ Mp4Box { 0 end end end } } {}
        = size ( vid_pager_u64be p src + off 8 )
        = head 16
    } {}
    ? == small 0 { = size - end off } {}
    ? < size head { ^ @ Mp4Box { 0 end end end } } {}
    ^ @ Mp4Box { name off + off head ? > size - end off end + off size }
}

// The first box called `name` in [off, end), name 0 when there is none.
@ _mp4_find inout VidPager p %VidSource src i off i end i name → Mp4Box {
    : ~ i at off
    ~ T {
        : Mp4Box b ( _mp4_box p src at end )
        ? | == . b name 0 == . b name name { ^ b } {}
        = at . b end
    }
    ^ @ Mp4Box { 0 end end end }
}

// `count` entries of `width` bytes each from `off`: a table left in the
// file. What a box claims past its own end is not there.
: Mp4Table { i off i count i width }

@ _mp4_no_table → Mp4Table { ^ @ Mp4Table { 0 0 1 } }

@ _mp4_table i off i count i width i end → Mp4Table {
    : i room ? > end off / - end off width 0
    ^ @ Mp4Table { off ? > count room room count width }
}

// The number at byte `at` of entry `k`; 0 past the table.
@ _mp4_entry inout VidPager p %VidSource src Mp4Table t i k i at → i {
    ? >= # u64 k # u64 . t count { ^ 0 } {}
    ^ ( vid_pager_u32be p src + + . t off * k . t width at )
}
