// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `a` went to `eat`, which released it; the arm hands the caller what is left.
// map: §2.2 | A2 | rejected | - | an option's payload is handed to a sink and then selected by an arm of a returned join (AGORA-1748)
$ `stdlib/core/string.nu`

: N { i n String t }

% Drop N { @ drop sink N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { n ( string_from `a text of its own, long enough` ) } }

@ eat sink N x → v {}

@ g b c b d → N {
    : N y ( mk 1 )
    : ?N l @ ?N { T ( mk 2 ) }
    ?? l { T a → { ? d { ( eat a ) } {} ^ ? c a y } F → {} }
    ^ ( mk 3 )
}

@ main → i {
    : N r ( g T T )
    ( nurl_println ( string_data . r t ) )
    ^ 0
}
