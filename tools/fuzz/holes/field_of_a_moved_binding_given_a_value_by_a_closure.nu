// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `b`'s value went to `r`; the closure gives a field of what is left a text that
// the next value of `b` overwrites.
// map: §2.11 | A2 | rejected | - | a closure gives a field of a binding whose value was moved a new value (AGORA-1748)
$ `stdlib/core/string.nu`

: P { String a i n }

@ text s t → String { ^ ( string_from t ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ main → i {
    : ~ P b @ P { ( text `first, long enough for the heap` ) 1 }
    : P r b
    : ( @ v ) set \ → v { = . b a ( text `the closure's text, long enough` ) }
    ( set )
    = b @ P { ( text `second, long enough for the heap` ) 2 }
    ( show . r a )
    ( show . b a )
    ^ 0
}
