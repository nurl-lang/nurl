// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `@ ?Conn { T a }` written in a call's argument lends `a` to the call where the
// callee borrows it, and moves it in where the callee takes it over. Its
// temporary is not released after the call: `a` was, a second time.
// map: §7.6 | A2 | runs-clean | - | an option or a result literal in an argument over a name whose type has no copy (AGORA-1519)
$ `stdlib/core/string.nu`

: ~ i ended 0

: Conn { i n String t }

% Drop Conn { @ drop sink Conn c → v { = ended + ended . c n } }

: Box { Conn c i k }

@ mk i n → Conn { ^ @ Conn { n ( string_from `a text of its own, long enough` ) } }

@ look ? Conn o → i { ^ ?? o { T c → ( string_len . c t ) F → 0 } }

@ look_r ! Conn String o → i { ^ ?? o { T c → ( string_len . c t ) F e → 0 } }

@ eat sink ? Conn o → i { ^ ?? o { T c → . c n F → 0 } }

@ eatb sink Box o → i { ^ . . o c n }

@ lent → i {
    : Conn a ( mk 1 )
    ^ + ( look @ ?Conn { T a } ) + ( look_r @ !Conn String { T a } ) ( look @ ?Conn { T a } )
}

@ taken → i {
    : Conn a ( mk 10 )
    ^ ( eat @ ?Conn { T a } )
}

// (A closure that has the name of a function is not that function: this one
// takes nothing over.)
@ closures → i {
    : Conn a ( mk 100 )
    : Conn b ( mk 1000 )
    : ( @ i ? Conn ) eat \ ? Conn y → i { ^ ( look y ) }
    : ( @ i Box ) eatb \ Box y → i { ^ ( string_len . . y c t ) }
    ^ + ( eat @ ?Conn { T a } ) ( eatb @ Box { b 1 } )
}

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ main → i {
    ( want ( lent ) 90 `lent` ) ( want ended 1 `the end of lent` )
    ( want ( taken ) 10 `taken` ) ( want ended 11 `the end of taken` )
    ( want ( closures ) 60 `closures` ) ( want ended 1111 `the end of closures` )
    ^ 0
}
