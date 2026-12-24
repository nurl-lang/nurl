// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `keep` is another name for `k`, which reads `y` where `c` does not hold,
// and the view of `y` is made in the call.
// map: §2.2, §2.10 | A3 | rejected | - | the check before a call follows a second name of a value owned on some runs
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ grow String a s v → i {
    ( string_push_str a ` and a good deal more of it, so that the buffer has to grow and move away` )
    ^ ( nurl_str_len v )
}

@ f b c → i {
    : ~ String y ( mk )
    : ~ String k y
    ? c { = k ( mk ) } {}
    : String keep k
    ^ ( grow keep ( string_data y ) )
}

@ main → i { ^ - + ( f F ) ( f T ) 0 }
