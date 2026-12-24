// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `b` is a copy of `q`'s value where no arm ran. The binding that reads its
// field takes the old value over at the store, and there that value is still
// `q`'s: released twice.
// map: §7.6 | A2 | rejected | - | the reader of a field takes the old value over from a copy a call lent on some runs only (AGORA-1748)
$ `stdlib/core/string.nu`

: P { String a i n }

@ text s t → String { ^ ( string_from t ) }

@ show String x → v { ( nurl_println ( string_data x ) ) }

@ id P q → P { ^ q }

@ g P q b c → v {
    : ~ P b ( id q )
    ? c { = b @ P { ( text `the arm's own, long enough` ) 1 } } {}
    : String r . b a
    = . b a ( text `the new one, long enough too` )
    ( show r )
    ( show . b a )
}

@ main → i {
    : P q @ P { ( text `q's own text, long enough` ) 0 }
    ( g q T )
    ( g q F )
    ( show . q a )
    ^ 0
}
