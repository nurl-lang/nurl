// payload_of_an_option_lent_on_some_runs_leaves_its_lender_whole_runs_clean: `: ?K o ( pick v c )  : K y ?? o { T e → e F → ( mk ) }  = r y`, K with a `% Drop`: the arm took `v` for the payload's owner and gave it up, so the Vec and what it held were never released; where `pick` lends out of an option, the option's own value was lost on the other runs.
// On the runs the call lent, y borrows and the lender keeps all it has.
// map: §7.6 | A2 | runs-clean | - | AGORA-1807
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: P { K k String s }

@ pick ( Vec K ) v b c → ?K { ? c { ^ ( vec_get [K] v 0 ) } {} ^ @ ?K { T ( mk 2 ) } }

@ picko ? K o b c → ?K { ? c { ^ o } {} ^ @ ?K { T ( mk 3 ) } }

@ pickp P p b c → ?K { ? c { ^ @ ?K { T . p k } } {} ^ @ ?K { T ( mk 4 ) } }

@ stored b c → i {
    : ~ K r ( mk 5 )
    : ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( mk 1 ) )
    : ?K o ( pick v c )
    : K y ?? o { T e → e F → ( mk 7 ) }
    = r y
    ^ + . r n * 10 ( vec_len [K] v )
}

@ read b c → i {
    : ?K w @ ?K { T ( mk 1 ) }
    : ?K o ( picko w c )
    : K y ?? o { T e → e F → ( mk 7 ) }
    ^ + . y n * 10 ?? w { T k → . k n F → 0 }
}

@ joined b c → i {
    : P w @ P { ( mk 1 ) ( string_from `another text of its own` ) }
    : ?K o ( pickp w c )
    : K y ?? o { T e → { e } F → { ( mk 7 ) } }
    : K z ? c y ( mk 8 )
    ^ + . z n * 10 ( string_len . w s )
}

@ main → i {
    ( nurl_println_int ( stored T ) )
    ( nurl_println_int ( stored F ) )
    ( nurl_println_int ( read T ) )
    ( nurl_println_int ( read F ) )
    ( nurl_println_int ( joined T ) )
    ( nurl_println_int ( joined F ) )
    ^ 0
}
