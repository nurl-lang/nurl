// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `b` is a copy of a struct the caller keeps. A new value for its field
// leaves the old one with the caller: `v` reads it and does not own it.
// map: §7.6 | A2 | runs-clean | - | a store hands a field's old value over only where the struct owns it
$ `stdlib/core/string.nu`

: P { String a i n }

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int k ) ) ) }

@ given_a_new_value P c0 → i {
    : ~ P b c0
    : ~ String v . b a
    = . b a ( mk 22 )
    = v ( mk 333 )
    ^ + ( string_len v ) ( string_len . b a )
}

@ read_on P c0 b c → i {
    : ~ P b c0
    : String v ? c . b a . b a
    = . b a ( mk 22 )
    ^ + ( string_len v ) ( string_len . b a )
}

// …by a name that is given no other value, too.
@ read_by_name P c0 → i {
    : ~ P b c0
    : String v . b a
    = . b a ( mk 22 )
    ^ + ( string_len v ) ( string_len . b a )
}

@ copy_of_an_inout_parameter inout P c0 b c → i {
    : P b c0
    : ~ String v ? c . b a ( mk 4444 )
    = . b a ( mk 22 )
    ^ + ( string_len v ) ( string_len . b a )
}

@ main → i {
    : ~ P p @ P { ( mk 1 ) 0 }
    : ~ i n ( given_a_new_value p )
    = n + n + ( read_on p T ) ( read_on p F )
    = n + n + ( copy_of_an_inout_parameter p T ) ( copy_of_an_inout_parameter p F )
    ? != ( read_by_name p ) 65 { ( nurl_eprintln `probe check failed: read by name` ) } {}
    ? != + n ( string_len . p a ) 362 {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: 362 expected, not ` ( nurl_str_int + n ( string_len . p a ) ) ) )
    } {}
    ^ 0
}
