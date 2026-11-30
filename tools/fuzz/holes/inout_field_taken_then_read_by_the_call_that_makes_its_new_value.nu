// map: §2.1 | A2 | rejected | - | AGORA-947: a field a sink took, read by the call whose result the same statement stores back into it
// AGORA-947 (closed): refused - `grow` reads `. h buf` while it is still empty; the store gives it a value only after the call (main 79b43d4: accepted, the store's row was walked before the call's, and vec_push faulted on the null handle; the two-statement form was refused)
$ `stdlib/core/vec.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → v {}

@ grow ( Vec u ) v → ( Vec u ) {
    ( vec_push [u] v # u 1 )
    ^ ( vec_new [u] )
}

@ cycle inout Holder h → v {
    ( take . h buf )
    = . h buf ( grow . h buf )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 9 )
    ( cycle h )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
