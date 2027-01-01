// AGORA-2244: a function hands back an element of the Vec it was given on one
// path, lent, and a value of its own on another.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Value { Nil Number i Text String }

: Row { ( Vec Value ) values i id }

@ value_at Row r i k → Value {
    ? >= k ( vec_len [Value] . r values ) { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] . r values k )
}

@ measure Row r i k → i {
    : Value v ( value_at r k )
    ^ ?? v { Nil → 0 Number n → n Text s → ( string_len s ) }
}

@ main → i {
    : Row r @ Row { ( vec_new [Value] ) 1 }
    ( vec_push [Value] . r values @ Value { Number 4 } )
    ( vec_push [Value] . r values @ Value { Text ( string_from `abc` ) } )
    ^ ? == 7 + + ( measure r 0 ) ( measure r 1 ) ( measure r 2 ) 0 1
}
