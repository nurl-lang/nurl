// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// The closure writes into the copy, and where that borrows `q`'s value the text
// it stores is nobody's to release.
// map: §7.6 | A2 | rejected | - | a closure gives a field of a copy a value that nothing would release (AGORA-1748)
$ `stdlib/core/string.nu`

: P { String a i n }

@ text s t → String { ^ ( string_from t ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ g P q b c → v {
    : ~ P b q
    ? c { = b @ P { ( text `the arm's own, long enough` ) 1 } } {}
    : ( @ v ) set \ → v { = . b a ( text `the closure's text, long enough` ) }
    ( set )
    ( show . b a )
}

@ main → i {
    : P q @ P { ( text `q's own text, long enough` ) 0 }
    ( g q F )
    ( show . q a )
    ^ 0
}
