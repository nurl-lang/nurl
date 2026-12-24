// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `k` reads `y` where `c` does not hold. A call may be handed it beside a
// view of another text, beside `y` itself, and beside a view of `y` that the
// callee only reads.
// map: §2.2, §2.10 | A3 | runs-clean | - | the check before a call refuses only what the callee's changes may reach
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ grow String a s v → i {
    ( string_push_str a `, and more` )
    ^ ( nurl_str_len v )
}

@ both String a String b → i {
    ( string_push_str a `, and more` )
    ^ ( string_len b )
}

@ peek String a s v → i { ^ + ( string_len a ) ( nurl_str_len v ) }

@ f b c → i {
    : ~ String y ( mk )
    : String other ( mk )
    : ~ String k y
    ? c { = k ( mk ) } {}
    : i a ( peek k ( string_data y ) )
    : i b ( grow k ( string_data other ) )
    : i d ( both k y )
    ^ + a + b d
}

@ check s what i got i want → v {
    ? == got want {} {
        ( nurl_eprint ( nurl_str_cat3 `probe check failed: ` what ` got ` ) )
        ( nurl_eprint ( nurl_str_int got ) )
        ( nurl_eprint `\n` )
    }
}

@ main → i {
    ( check `where k reads y` ( f F ) + + + 30 30 30 + 30 20 )
    ( check `where k owns` ( f T ) + + + 30 30 30 30 )
    ^ 0
}
