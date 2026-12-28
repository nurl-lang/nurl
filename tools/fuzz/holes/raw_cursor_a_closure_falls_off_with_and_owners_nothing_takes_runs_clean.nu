// raw_cursor_a_closure_falls_off_with_and_owners_nothing_takes_runs_clean: AGORA-1863 — a closure falling off its end with a `: ~ s` cursor given a call's text handed back released text; an owned slice a `??` gives as a statement, a struct literal as an arm's value, the last value of a bare block and a join of closures in one were released by nobody.
// map: §7.6 | B | runs-clean | - | AGORA-1863 guard: a closure's fall-off raw cursor, and four owners discarded as a statement
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: PG { String a }

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string that is long enough ` ( nurl_str_int k ) ) ) }

@ raw i k → s { ^ ( nurl_str_cat `raw text made here ` ( nurl_str_int k ) ) }

@ texts i k → [String { ^ [String | ( mk k ) ( mk 2 )] }

@ list i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ main → i {
    : ( @ s ) g \ → s { : ~ s c `` = c ( raw 3 ) c }
    ( nurl_println ( g ) )
    : ?i o @ ?i { T 1 }
    ?? o { T a → { ( texts a ) } F → { ( texts 9 ) } }
    : i n 3
    ? > n 0 { @ PG { ( mk 1 ) } } {}
    { ( list 1 ) }
    : String cap ( mk 4 )
    { ? > n 2 { \ → i { ^ + n ( string_len cap ) } } { \ → i { ^ n } } }
    ^ 0
}
