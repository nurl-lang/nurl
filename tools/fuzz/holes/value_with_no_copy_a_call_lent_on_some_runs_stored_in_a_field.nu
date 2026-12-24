// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// Where no arm ran, `b` is `q`'s value, and `h` would hold it as well.
// map: §7.6 | A2 | rejected | - | a value with no copy that a call lent on some runs is stored in a field (AGORA-1748)
$ `stdlib/core/string.nu`

: N { i n String t }

% Drop N { @ drop sink N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { n ( string_from `a text of its own, long enough` ) } }

: H { N v i z }

@ id N q → N { ^ q }

@ g inout H h N q b c → v {
    : ~ N b ( id q )
    ? c { = b ( mk 2 ) } {}
    = . h v b
}

@ main → i {
    : ~ H h @ H { ( mk 1 ) 0 }
    : N q ( mk 3 )
    ( g h q F )
    ( nurl_println ( string_data . . h v t ) )
    ^ 0
}
