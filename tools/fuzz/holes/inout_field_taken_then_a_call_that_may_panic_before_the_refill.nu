// map: §2.1 | A2 | rejected | - | AGORA-948: an inout parameter's taken field across a call the module's panic graph says may panic
// AGORA-948: refused - `next` may panic while `. h buf` is still empty, and a `recover`ing caller then pushes through the null handle; the report waits for the module's panic graph and stands (the guard beside it, with a `next` that cannot panic, is accepted)
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ take sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ next i k → i {
    ? > k 2 { ( panic `in next` ) } {}
    ^ + k 1
}

@ cycle inout Holder h i k → v {
    : i got ( take . h buf )
    : i n ( next k )
    = . h buf ( vec_new [u] )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    ( vec_push [u] . h buf # u 66 )
    : !v PanicInfo r ( recover \ → v { ( cycle h 3 ) } )
    ( vec_push [u] . h buf # u 65 )
    ( nurl_println_int ( vec_len [u] . h buf ) )
    ^ 0
}
