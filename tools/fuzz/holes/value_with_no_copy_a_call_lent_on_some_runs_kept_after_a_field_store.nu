// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// The new field is `b`'s own; the rest is `q`'s still where no arm ran.
// map: §7.6 | A2 | rejected | - | a copy with no copy to give, lent on some runs, is pushed after one of its fields was given a value (AGORA-1748)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { i n String t }

% Drop N { @ drop sink N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { n ( string_from `a text of its own, long enough` ) } }

@ id N q → N { ^ q }

@ eat sink N x → v {}

@ g ( Vec N ) v N q b c → v {
    : ~ N b ( id q )
    ? c { = b ( mk 2 ) } {}
    = . b t ( string_from `the new text, long enough too` )
    ( vec_push [N] v b )
}

@ main → i {
    : N q ( mk 3 )
    : ( Vec N ) v ( vec_new [N] )
    ( g v q F )
    ( nurl_println ( string_data . q t ) )
    ^ 0
}
