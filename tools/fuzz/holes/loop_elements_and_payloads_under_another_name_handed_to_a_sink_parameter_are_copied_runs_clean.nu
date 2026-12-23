// loop_elements_and_payloads_under_another_name_handed_to_a_sink_parameter_are_copied_runs_clean: `~ x xs { : String y x  ( eat y ) }`, and the same of a payload of `vec_get`, of an enum and of an option field: `y` borrows what its holder keeps, and the callee gets a copy
// Closed (AGORA-1506): `: T y x` of a value that stays where it is marks `y` as another name of it (__names_element, `__slel` 3), and what takes `y` is handed a copy, as of `. xs k`.
// main 3986f4e: heap-use-after-free under AddressSanitizer at the holder's release, for a Vec's and a slice's element and for each payload.
// map: §7.6 | A1 | runs-clean | - | AGORA-1506: a loop's element or a lent payload under another name (`: T y x`) handed to a `sink` is copied for the callee; its holder keeps it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { String s i n }
: | E { One String Two i }
: O { ? String o i n }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, number ` ( nurl_str_int n ) ) ) }

@ eat sink String a → i { ^ ( string_len a ) }

@ eatp sink P a → i { ^ + ( string_len . a s ) . a n }

@ main → i {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( mk 1 ) )
    ( vec_push [String] v ( mk 2 ) )
    ~ x v { : String y x ( nurl_println_int ( eat y ) ) }
    ~ x v { : String y x : String z y ( nurl_println_int ( eat z ) ) }
    ~ x v { : ~ String y x ( nurl_println_int ( eat y ) ) }
    : [String xs [String | ( mk 3 ) ( mk 4 )]
    ~ x xs { : String y x ( nurl_println_int ( eat y ) ) }
    : ( Vec P ) ps ( vec_new [P] )
    ( vec_push [P] ps @ P { ( mk 5 ) 5 } )
    ~ x ps { : P y x ( nurl_println_int ( eatp y ) ) }
    ~ x ps { : String y . x s ( nurl_println_int ( eat y ) ) }
    ~ x ps { : P y x ( nurl_println_int ( eat . y s ) ) }
    ?? ( vec_get [String] v 0 ) { T x → { : String y x ( nurl_println_int ( eat y ) ) } F → {} }
    : ?String g ( vec_get [String] v 1 )
    ?? g { T x → { : String y x ( nurl_println_int ( eat y ) ) } F → {} }
    : E e @ E { One ( mk 6 ) }
    ?? e { One x → { : String y x ( nurl_println_int ( eat y ) ) } Two n → {} }
    : O o @ O { @ ?String { T ( mk 7 ) } 7 }
    ?? . o o { T x → { : String y x ( nurl_println_int ( eat y ) ) } F → {} }
    // (each holder still has what it held)
    ~ x v { ( nurl_println ( string_data x ) ) }
    ~ x xs { ( nurl_println ( string_data x ) ) }
    ~ x ps { ( nurl_println ( string_data . x s ) ) }
    ?? e { One x → { ( nurl_println ( string_data x ) ) } Two n → {} }
    ^ 0
}
