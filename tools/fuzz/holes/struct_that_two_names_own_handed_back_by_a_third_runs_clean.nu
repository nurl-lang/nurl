// struct_that_two_names_own_handed_back_by_a_third_runs_clean: AGORA-2015 — a cursor over a struct, or over a field of another, is given a field of its own that is not the first, and a name for it is handed back, bare or in a literal
// Closed: two names hold one value where all the fields it owns are the same. Told by the first one alone, the result took the value over with a field that the cursor released; and a field that a view was copied out of was emptied all the same.
// main 2f80eaa1: accepted; AddressSanitizer: heap-use-after-free, and a leak.
// map: §2.2 | A2 | runs-clean | - | AGORA-2015: a struct that two names own field by field, handed back by a third
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: E { String under String other }
: W { E e i n }

@ mk → E { ^ @ E { ( string_from `the first text, long enough for a heap buffer` ) ( string_from `another text, long enough for a heap buffer` ) } }

@ keep ( Vec E ) v sink E e → v { ( vec_push [E] v e ) }

@ show E e → v {
    ( nurl_println ( string_data . e under ) )
    ( nurl_println ( string_data . e other ) )
}

@ bare → E {
    : E g ( mk )
    : ~ E x g
    = . x other ( string_from `changed, and long enough for a heap buffer too` )
    : E y x
    ^ y
}

@ of_a_field → W {
    : W w @ W { ( mk ) 1 }
    : ~ E x . w e
    = . x under ( string_from `changed, and long enough for a heap buffer too` )
    : E y x
    ^ @ W { y 3 }
}

@ in_an_option b change → ?E {
    : E g ( mk )
    : ~ E x g
    ? change { = . x other ( string_from `changed, and long enough for a heap buffer too` ) } {}
    : E y x
    ^ @ ?E { T y }
}

@ main → i {
    ( show ( bare ) )
    : W w ( of_a_field )
    ( show . w e )
    ?? ( in_an_option T ) {
        T e → ( show e )
        F → {}
    }
    ?? ( in_an_option F ) {
        T e → ( show e )
        F → {}
    }
    ^ 0
}
