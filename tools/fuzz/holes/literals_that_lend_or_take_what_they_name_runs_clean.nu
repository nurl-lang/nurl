// literals_that_lend_or_take_what_they_name_runs_clean: beside the refusals of AGORA-1861 and AGORA-1906: a literal that a callee only reads lends what it names, by whatever name; one that is read where it stands takes a local, and copies a String the function borrows.
// Closed: nothing here was open.
// Beside AGORA-1906.
// map: §7.6 | A2 | runs-clean | - | a literal argument lends, a literal read in place takes or copies: each value is released once
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: B { ? H f i z }

@ read B y → i { ^ ?? . y f { T h → + . h n ( string_len . h t ) F → 0 } }

@ eat sink ? H x → i { ^ ?? x { T h → ( string_len . h t ) F → 0 } }

@ id ? H x → ?H { ^ x }

: S { String t i z }

@ lit ? H o → i { ^ + ( read @ B { o 1 } ) ( read { @ B { o 1 } } ) }

@ arm b c → i {
    : ?H k ( mo 5 )
    ^ ( read ? c @ B { k 1 } @ B { ( mo 2 ) 1 } )
}

@ lent b c → i {
    : ?H a ( mo 1 )
    : ?H k ( id ? c a ( mo 2 ) )
    ^ + ( read @ B { k 1 } ) ( read { @ B { k 1 } } )
}

@ again b c → i {
    : ?H a ( mo 1 )
    : ?H k ? c a ( mo 2 )
    : B y @ B { k 1 }
    ^ ( read y )
}

@ gone → i {
    : ?H k ( mo 6 )
    ^ . @ B { k 1 } z
}

@ text String s → i { ^ + . @ S { s 1 } z ( string_len . @ S { s 1 } t ) }

@ main → i {
    : ?H o ( mo 9 )
    ( nurl_println_int ( lit o ) )
    ( nurl_println_int + ( arm T ) ( arm F ) )
    ( nurl_println_int + ( lent T ) ( lent F ) )
    ( nurl_println_int + ( again T ) ( again F ) )
    ( nurl_println_int ( gone ) )
    : String s ( string_from `a text long enough for the heap` )
    ( nurl_println_int + ( text s ) ( string_len s ) )
    ^ 0
}
