// AGORA-2244: an element that a function hands back on one path, and a value
// of its own on another, is read after the Vec was cleared. No certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Value { Nil Number i Text String }

@ value_at ( Vec Value ) v i k → Value {
    ? >= k ( vec_len [Value] v ) { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] v k )
}

@ main → i {
    : ( Vec Value ) v ( vec_new [Value] )
    ( vec_push [Value] v @ Value { Text ( string_from `abc` ) } )
    : Value e ( value_at v 0 )
    ( vec_clear [Value] v )
    ^ ?? e { Nil → 0 Number n → n Text s → ( string_len s ) }
}
