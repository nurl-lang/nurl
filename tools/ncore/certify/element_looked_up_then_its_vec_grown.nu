// AGORA-2244: what a lookup hands back on one path is an element's inside: a
// push moves the Vec's buffer, and not what an element owns.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Value { Nil Number i Text String }

@ value_at ( Vec Value ) v i k → Value {
    ? >= k ( vec_len [Value] v ) { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] v k )
}

@ size Value v → i { ^ ?? v { Nil → 0 Number n → n Text s → ( string_len s ) } }

@ main → i {
    : ( Vec Value ) v ( vec_new [Value] )
    ( vec_push [Value] v @ Value { Text ( string_from `abc` ) } )
    : Value e ( value_at v 0 )
    ( vec_push [Value] v @ Value { Number 1 } )
    ^ - ( size e ) 3
}
