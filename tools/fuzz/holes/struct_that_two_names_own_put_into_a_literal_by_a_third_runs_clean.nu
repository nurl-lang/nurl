// struct_that_two_names_own_put_into_a_literal_by_a_third_runs_clean: AGORA-2015 — a cursor over a struct is given a field of its own, and a name for that cursor is put into a struct literal, an option, a field, or a closure
// Closed: whose a value with several owned fields is, is asked of all of them, and a name that has its value through such a cursor is lent it. The literal took the value over, and the field was released with the cursor too.
// main 2f80eaa1: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.2 | A2 | runs-clean | - | AGORA-2015: a struct that two names own field by field, put into a literal, an option, a field or a closure by a third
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

@ take ( Vec E ) v sink W w → v { ( vec_push [E] v . w e ) }

@ go ( Vec E ) out → v {
    : E g ( mk )
    : ~ E x g
    = . x under ( string_from `changed, and long enough for a heap buffer too` )
    : E y x
    : W l @ W { y 3 }
    ( keep out . l e )
    : ?E o @ ?E { T y }
    ?? o {
        T q → ( keep out q )
        F → {}
    }
    ( take out @ W { y 4 } )
    : ( @ v ) h \ → v { ( keep out y ) }
    ( h )
}

@ stored ( Vec E ) out → v {
    : E g ( mk )
    : ~ E x g
    = . x other ( string_from `changed, and long enough for a heap buffer too` )
    : E y x
    : ~ E z y
    : ~ W l @ W { ( mk ) 1 }
    = . l e z
    ( keep out . l e )
}

@ main → i {
    : ( Vec E ) out ( vec_new [E] )
    ( go out )
    ( stored out )
    : ~ i k 0
    ~ < k ( vec_len [E] out ) {
        ( show ( vec_at [E] out k ) )
        = k + k 1
    }
    ? != ( vec_len [E] out ) 5 { ( nurl_eprintln `probe check failed: an element is lost` ) } {}
    ^ 0
}
