// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `k` reads `y` where `c` does not hold. `grow` pushes to it, which moves
// the buffer `v` views, and then reads `v`.
// map: §2.2, §2.10 | A3 | rejected | - | the check before a call follows what an argument reads on the runs it owns nothing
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
    : s v ( string_data y )
    ^ ( grow k v )
}

@ main → i { ^ - + ( f F ) ( f T ) 0 }
