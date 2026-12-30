// (AGORA-2134) A call's result that a slot takes over: the register it came in is a name of the
// slot's value from there, not a value of its own.
$ `stdlib/core/vec.nu`

@ made i n → ( Vec i ) {
    : ( Vec i ) out ( vec_with_cap [i] 4 )
    ( vec_push [i] out n )
    ^ out
}

@ took i n → i {
    : ( Vec i ) v ( made n )
    ^ + ( vec_len [i] v ) n
}

@ main → i {
    ( nurl_println_int ( took 1 ) )
    ^ 0
}
