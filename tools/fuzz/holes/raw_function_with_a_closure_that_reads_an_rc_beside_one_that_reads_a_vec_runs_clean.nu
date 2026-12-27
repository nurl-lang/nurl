// raw_function_with_a_closure_that_reads_an_rc_beside_one_that_reads_a_vec_runs_clean: two closures of a function, the first one with an Rc in hand, the second one with a `( Vec String )` that it only reads, while the caller holds a view of an element.
// Guard for AGORA-1862: the second closure was taken for one that changes the Vec, and the call was refused. With the two the other way round it was not.
// map: §7.6 | A2 | runs-clean | - | what a closure may change behind a handle is told by its own body and by a capture that can hold one
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: KS { String t i n }

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `other text, long enough for heap` ) }

unsafe @ look ( Rc KS ) r ( Vec String ) v → i {
    : *u p ( nurl_alloc 8 )
    ( nurl_free p )
    : ( @ i ) one \ → i { ^ . ( rc_get [KS] r ) n }
    : ( @ i ) two \ → i { ^ ( vec_len [String] v ) }
    ^ + ( one ) ( two )
}

@ main → i {
    : ( Rc KS ) r ( rc_new [KS] @ KS { ( st 1 ) 1 } )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( st 2 ) )
    ?? ( vec_get [String] v 0 ) {
        T a → {
            : s w ( string_data a )
            : i n ( look r v )
            ( nurl_println w )
            ( nurl_println_int n )
        }
        F → {}
    }
    ^ 0
}
