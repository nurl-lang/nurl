// closure_over_a_borrowed_element_run_after_the_vec_is_cleared: …an element of a Vec, after the Vec is cleared (AGORA-1950).
// map: §7.5 | A2 | rejected | - | AGORA-1950: a closure that reads a binding it holds by reference reads what the binding borrows
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk s t → String { ^ ( string_from t ) }

: H { String s i n }

: W { H h i m }

@ len H h → i { ^ ( string_len . h s ) }

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v @ H { ( mk `a text long enough for the heap` ) 1 } )
    ?? ( vec_get [H] v 0 ) { T e → { : ~ H b e : ( @ i ) g \ → i { ^ ( len b ) } ( vec_clear [H] v ) ( nurl_println_int ( g ) ) } F → {} }
    ^ 0
}
