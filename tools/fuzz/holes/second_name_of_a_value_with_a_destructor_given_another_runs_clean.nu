// second_name_of_a_value_with_a_destructor_given_another_runs_clean: a `: ~` name of
// a value that cannot be copied borrows it, as one of a String does; given
// another value, it releases nothing of its source.
// map: §2.2, §7.6 | A2 | runs-clean | - | a `: ~` name took the value over, and `=` released it under its source (AGORA-1503, AGORA-1579)
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: W { H h i k }

: | E { Has H None }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ num H h → i { ^ + . h n ( string_len . h t ) }

@ see E e → i { ^ ?? e { Has h → ( num h ) None → 0 } }

@ eat sink H h → i { ^ ( num h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ whole b c → v {
    : H a ( mk 1 )
    : ~ H y a
    ? c { = y ( mk 2 ) } {}
    ( check == ( num a ) 40 `the source` )
    ( check == ( num y ) ? c 41 40 `its second name` )
}

@ in_a_struct → v {
    : W w @ W { ( mk 3 ) 1 }
    : ~ W y w
    = y @ W { ( mk 4 ) 2 }
    ( check == ( num . w h ) 42 `a struct that holds one` )
}

@ in_an_enum → v {
    : E e @ E { Has ( mk 5 ) }
    : ~ E y e
    = y @ E { None }
    ( check == ( see e ) 44 `an enum` )
    ( check == ( see y ) 0 `the enum's second name` )
}

@ of_a_sink sink H p → i {
    : ~ H y p
    = y ( mk 7 )
    ^ - ( num p ) ( num y )
}

@ in_a_loop → v {
    : H a ( mk 8 )
    : ~ i k 0
    ~ < k 2 {
        : ~ H y a
        = y ( mk + 10 k )
        = k + k 1
    }
    ( check == ( eat a ) 47 `the source, after a loop` )
}

@ two_names → v {
    : H a ( mk 20 )
    : ~ H x a
    : ~ H y x
    = x ( mk 21 )
    ( check == ( num y ) 59 `a second name of a second name` )
    ( check == ( num a ) 59 `their source` )
}

@ main → i {
    ( whole T )
    ( whole F )
    ( in_a_struct )
    ( in_an_enum )
    ( check == ( of_a_sink ( mk 6 ) ) - 0 1 `a parameter taken over` )
    ( in_a_loop )
    ( two_names )
    ^ 0
}
