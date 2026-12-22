// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// The store into `. h f` hands the old value to `keep` where `keep` holds
// it. Where it holds `y`, the push through it moves the buffer `v` views.
// map: §2.2, §2.10 | A3 | rejected | - | a binding a store hands one arm's value still reads the other arm
$ `stdlib/core/string.nu`

: H { String f i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b c → i {
    : ~ H h @ H { ( mk ) 1 }
    : ~ String y ( mk )
    : ~ String keep ? c . h f y
    = . h f ( mk )
    : s v ( string_data y )
    ( string_push_str keep ` and a good deal more of it, so that the buffer has to grow and move away` )
    ^ + ( nurl_str_len v ) ( string_len keep )
}

@ main → i { ^ - + ( f F ) ( f T ) 0 }
