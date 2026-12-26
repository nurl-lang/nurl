// option_elements_of_a_getter_taken_or_lent_runs_clean: beside the refusals of AGORA-1903: the zeros of an option are its `F`, so an option element is taken out of its slot, by a literal and by a sink; a closure's literal argument is lent it.
// Closed: nothing here was open.
// Beside AGORA-1903.
// map: §7.6 | A2 | runs-clean | - | option elements with no copy that a getter lent: taken where the slot can be left empty, lent in a closure
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: B { ? H f i z }

@ read B y → i { ^ ?? . y f { T h → + . h n ( string_len . h t ) F → 0 } }

@ eat sink ? H x → i { ^ ?? x { T h → ( string_len . h t ) F → 0 } }

@ one → ( Vec ? H ) { : ( Vec ? H ) v ( vec_new [? H] ) ( vec_push [? H] v ( mo 1 ) ) ^ v }

@ sunk → i {
    : ( Vec ? H ) v ( one )
    : i r ?? ( vec_get [? H] v 0 ) { T a → ( eat a ) F → 0 }
    ^ + r ?? ( vec_get [? H] v 0 ) { T a → ?? a { T h → . h n F → 100 } F → 0 }
}

@ bound → i {
    : ( Vec ? H ) v ( one )
    ^ ?? ( vec_get [? H] v 0 ) { T a → { : B y @ B { a 1 } ( read y ) } F → 0 }
}

@ captured → i {
    : ( Vec ? H ) v ( one )
    : ( @ i ) g \ → i { ^ ?? ( vec_get [? H] v 0 ) { T a → ( read @ B { a 1 } ) F → 0 } }
    ^ + ( g ) ( g )
}

@ main → i {
    ( nurl_println_int ( sunk ) )
    ( nurl_println_int ( bound ) )
    ( nurl_println_int ( captured ) )
    ^ 0
}
