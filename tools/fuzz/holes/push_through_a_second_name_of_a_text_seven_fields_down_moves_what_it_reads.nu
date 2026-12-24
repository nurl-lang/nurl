// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `keep` reads the text at the bottom of `r` where `c` does not hold. The
// push through it moves the buffer `v` views, however deep the text lies.
// map: §2.2, §2.10 | A3 | rejected | - | a place cut at the path limit has no type to rule it out by
$ `stdlib/core/string.nu`

: H { String t i n }
: H1 { H h i n }
: H2 { H1 h i n }
: H3 { H2 h i n }
: H4 { H3 h i n }
: H5 { H4 h i n }
: H6 { H5 h i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b c → i {
    : ~ H6 r @ H6 { @ H5 { @ H4 { @ H3 { @ H2 { @ H1 { @ H { ( mk ) 1 } 1 } 1 } 1 } 1 } 1 } 1 }
    : ~ String k . . . . . . . r h h h h h h t
    ? c { = k ( mk ) } {}
    : String keep k
    : s v ( string_data . . . . . . . r h h h h h h t )
    ( string_push_str keep ` and a good deal more of it, so that the buffer has to grow and move away` )
    ^ ( nurl_str_len v )
}

@ main → i { ^ - + ( f F ) ( f T ) 0 }
