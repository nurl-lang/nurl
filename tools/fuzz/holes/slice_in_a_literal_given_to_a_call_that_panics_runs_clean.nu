// slice_in_a_literal_given_to_a_call_that_panics_runs_clean: AGORA-1932 — a struct or an option literal made for a call, with a slice of its own in it: a panic in the callee left the slice to nobody, where a String or a Vec in its place was released.
// map: §7.6 | B | runs-clean | - | AGORA-1932: an argument literal's slice is in the panic journal while the call runs
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: O { [i sl i k }

: N { O o i k }

: OS { [String sl i k }

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ boom i n → i { ^ / 5 - n 9 }

@ one O q i n → i { ^ + . . q sl 0 ( boom n ) }

@ two N q → i { ^ ( boom . q k ) }

@ opt ? O q → i { ^ ( boom 9 ) }

@ ops ? [i q → i { ^ ( boom 9 ) }

@ own OS q → i { ^ ( boom 9 ) }

@ kept sink O q → i { ^ ( boom 9 ) }

@ main → i {
    ( nurl_println_int ( one @ O { [i | 1 2] 1 } 4 ) )
    ( recover \ → v { ( nurl_println_int ( one @ O { [i | 1 2] 1 } 9 ) ) } )
    ( recover \ → v { ( nurl_println_int ( two @ N { @ O { [i | 1 2] 1 } 9 } ) ) } )
    ( recover \ → v { ( nurl_println_int ( opt @ ?O { T @ O { [i | 1 2] 1 } } ) ) } )
    ( recover \ → v { ( nurl_println_int ( ops @ ?[i { T [i | 1 2] } ) ) } )
    ( recover \ → v { ( nurl_println_int ( own @ OS { [String | ( st 1 ) ( st 2 )] 1 } ) ) } )
    ( recover \ → v { ( nurl_println_int ( kept @ O { [i | 1 2] 1 } ) ) } )
    ^ 0
}
