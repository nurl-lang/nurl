// map: §2.1 | A2 | rejected | - | AGORA-947: a local struct's field a sink took, read by the call whose result the same statement stores back into it
// AGORA-947 (closed): refused - as for an `inout` parameter's field: the call reads the field empty, the store revives it afterwards (main 79b43d4: accepted, a SEGV in vec_push)
$ `stdlib/core/vec.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → v {}

@ grow ( Vec u ) v → ( Vec u ) {
    ( vec_push [u] v # u 1 )
    ^ ( vec_new [u] )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 9 )
    ( take . h buf )
    = . h buf ( grow . h buf )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
