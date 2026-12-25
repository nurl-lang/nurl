// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// A copy a call lent, given a field of its own, while the old one is read by a
// binding of a call, of a `?`, or of a `: ~` name: that value is still where the
// copy was read from, and each of them reads it there.
// map: §7.6 | A2 | runs-clean | - | only a binding that names the field of a lent copy takes its old value over (AGORA-1748)
$ `stdlib/core/string.nu`

: ~ i made 0
: ~ i ended 0

: P { String a i n }

% Drop P { @ drop sink P x → v { = ended + ended 1 } }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int n ) ) ) }

@ digit String s → i { ^ - ( nurl_str_get ( string_data s ) 31 ) 48 }

@ mk i n → P { = made + made 1 ^ @ P { ( text n ) n } }

@ id P q → P { ^ q }

@ gets P x → String { ^ . x a }

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ by_call P q → i {
    : ~ P b ( id q )
    : String r ( gets b )
    = . b a ( text 9 )
    ^ + * 10 ( digit r ) ( digit . b a )
}

@ by_join P q b c → i {
    : ~ P b ( id q )
    : String r ? c . b a ( text 5 )
    = . b a ( text 9 )
    ^ + * 10 ( digit r ) ( digit . b a )
}

@ by_mutable P q → i {
    : ~ P b ( id q )
    : ~ String r . b a
    = . b a ( text 9 )
    ^ + * 10 ( digit r ) ( digit . b a )
}

@ after_an_arm P q b c → i {
    : ~ P b ( id q )
    ? c { = b ( mk 7 ) } {}
    : String r ( gets b )
    = . b a ( text 9 )
    ^ + * 10 ( digit r ) ( digit . b a )
}

@ main → i {
    {
        : P q ( mk 3 )
        ( want ( by_call q ) 39 `a call` )
        ( want ( by_join q T ) 39 `a join, lent` )
        ( want ( by_join q F ) 59 `a join, its own` )
        ( want ( by_mutable q ) 39 `a mutable name` )
        ( want ( after_an_arm q T ) 79 `an arm's own value` )
        ( want ( after_an_arm q F ) 39 `lent past an arm` )
        ( want ( digit . q a ) 3 `the owner` )
    }
    ( want ended made `the destructors` )
    ^ 0
}
