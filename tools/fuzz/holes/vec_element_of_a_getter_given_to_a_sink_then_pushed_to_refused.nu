// vec_element_of_a_getter_given_to_a_sink_then_pushed_to_refused: `?? ( vec_get [( Vec H )] v 0 ) { T a → ( eat a ) … }`, then `( vec_push [H] b … )` to the same element: a Vec with no storage.
// Closed: an element with no copy whose zeros are no value of its type stays in its container.
// Beside AGORA-1903. ASan: SEGV on a null write.
// map: §7.6 | A2 | rejected | - | a Vec element with no copy that a getter lent, given to a sink: a push to its place wrote through null
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

@ eat sink ( Vec H ) g → i { ^ ( vec_len [H] g ) }

@ main → i {
    : ( Vec H ) w ( vec_new [H] )
    ( vec_push [H] w ( mk 1 ) )
    : ( Vec ( Vec H ) ) v ( vec_new [( Vec H )] )
    ( vec_push [( Vec H )] v w )
    : ~ i r ?? ( vec_get [( Vec H )] v 0 ) { T a → ( eat a ) F → 0 }
    ?? ( vec_get [( Vec H )] v 0 ) { T b → { ( vec_push [H] b ( mk 3 ) ) = r + r ( vec_len [H] b ) } F → {} }
    ^ r
}
