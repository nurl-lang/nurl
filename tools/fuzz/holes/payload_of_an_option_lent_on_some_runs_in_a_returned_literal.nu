// payload_of_an_option_lent_on_some_runs_in_a_returned_literal: `?? ( pick v c ) { T x → { ^ @ B { x 1 } } … }`, the option matched on the spot: the literal owned on every run what the call lent on some, and the caller released the element again.
// Refused: a literal has no flag for one field.
// map: §7.6 | A2 | rejected | - | AGORA-1774
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: B { H h i z }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ pick ( Vec H ) v b c → ?H {
    ? c { ^ ( vec_get [H] v 0 ) } {}
    ^ @ ?H { T ( mk 2 ) }
}

@ box ( Vec H ) v b c → B {
    ?? ( pick v c ) { T x → { ^ @ B { x 1 } } F → {} }
    ^ @ B { ( mk 3 ) 0 }
}

@ main → i {
    : ( Vec H ) v ( vec_new [H] )
    ( vec_push [H] v ( mk 1 ) )
    : B b ( box v T )
    ( nurl_println_int . . b h n )
    ^ 0
}
