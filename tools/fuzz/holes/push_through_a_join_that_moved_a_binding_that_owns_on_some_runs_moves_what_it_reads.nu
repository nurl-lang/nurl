// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// The join moves `k` into `keep`, and `k` reads `y` where `c` does not
// hold. The push through `keep` moves the buffer `v` views.
// map: §2.2, §2.10 | A3 | rejected | - | what a selected owner reads on the runs it owns nothing goes with it
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ f b c b d → i {
    : ~ String y ( mk )
    : ~ String k y
    ? c { = k ( mk ) } {}
    : String keep ? d k ( mk )
    : s v ( string_data y )
    ( string_push_str keep ` and a good deal more of it, so that the buffer has to grow and move away` )
    ^ + ( nurl_str_len v ) ( string_len keep )
}

@ main → i { ^ - + ( f F T ) ( f T T ) 0 }
