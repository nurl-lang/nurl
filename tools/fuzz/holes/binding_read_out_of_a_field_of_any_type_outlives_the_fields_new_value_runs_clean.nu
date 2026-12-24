// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// A store that replaces a field hands the old value to the binding read
// out of it, whatever the type: an option, a result, a closure in an enum.
// Only a String, a Vec, a struct of those and a handle were handed over;
// the rest were freed under the binding.
// map: §7.6 | A3 | runs-clean | - | the old value goes to the binding that holds it, for every owning type
$ `stdlib/core/string.nu`

: | En { Fun ( @ i i ) Zip }
: B { ? String o ! String i r En e i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ mkc i n → ( @ i i ) { : String z ( mk ) ^ \ i q → i { ^ + + q n ( string_len z ) } }

@ mkb i n → B { ^ @ B { @ ?String { T ( mk ) } @ !String i { T ( mk ) } @ En { Fun ( mkc n ) } n } }

@ f b c → i {
    : ~ B h ( mkb 5 )
    : ?String o . h o
    : !String i r . h r
    : En e . h e
    ? c {
        = . h o @ ?String { F }
        = . h r @ !String i { F 7 }
        = . h e @ En { Zip }
    } {}
    : i a ?? o { T s → ( string_len s ) F → 0 }
    : i b ?? r { T s → ( string_len s ) F k → k }
    ^ + + a b ?? e { Fun g → ( g 1 ) Zip → 0 }
}

@ main → i {
    ? != + ( f T ) ( f F ) 192 { ( nurl_eprintln `probe check failed: a binding lost the value it was given` ) } {}
    ^ 0
}
