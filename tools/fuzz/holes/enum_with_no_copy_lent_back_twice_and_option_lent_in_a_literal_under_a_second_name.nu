// enum_with_no_copy_lent_back_twice_and_option_lent_in_a_literal_under_a_second_name: `( us ( id ( id a ) ) )`, `a` an enum whose payload has a `% Drop`, and `: ?H b p  ^ @ B { b 1 }`: a type with no copy is copied nowhere, so a function that lends one lends it on every run, and a literal over a second name of a parameter keeps the field as the lend it is.
// Valid programs, which a rule about copies must not refuse.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: guard, found by the ownership matrix before the merge
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: | G { Full H Bare i }

: B { ? H f i k }

@ text → String { ^ ( string_from `a text long enough for the heap` ) }

@ mk i n → G { ^ @ G { Full @ H { n ( text ) } } }

@ number G x → i { ^ ?? x { Full q → . q n Bare q → q } }

@ id G x → G { ^ x }

@ option i n → ?H { ^ @ ?H { T @ H { n ( text ) } } }

// lent where `c` holds, the caller's own where not
@ boxed b c ? H p → B {
    : ?H b p
    ? c { ^ @ B { b 1 } } {}
    ^ @ B { ( option 4 ) 1 }
}

@ main → i {
    : G a ( mk 1 )
    ( nurl_println_int ( number ( id ( id a ) ) ) )
    : ?H p ( option 2 )
    {
        : B z ( boxed T p )
        ( nurl_println_int ?? . z f { T q → . q n F → 0 } )
    }
    {
        : B z ( boxed F p )
        ( nurl_println_int ?? . z f { T q → . q n F → 0 } )
    }
    ( nurl_println_int ?? p { T q → . q n F → 0 } )
    ^ 0
}
