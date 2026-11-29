// map: §2.1 | A2 | rejected | - | AGORA-947: an inout parameter's field refilled, in one statement, by the sink that took it, which may panic
// AGORA-947 (neighbour of AGORA-939): refused - `inner` takes `. h buf` as the call starts, so a panic in it hands `h` back to a `recover`ing caller with `buf` empty, whatever the store after it would have put there
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Holder { ( Vec u ) buf }

@ inner sink ( Vec u ) v i k → ( Vec u ) {
    ? > k 2 { ( panic `in the sink` ) } {}
    ^ v
}

@ cycle inout Holder h i k → v {
    = . h buf ( inner . h buf k )
}

@ main → i {
    : ~ Holder h @ Holder { ( vec_new [u] ) }
    : !v PanicInfo r ( recover \ → v { ( cycle h 3 ) } )
    ( vec_push [u] . h buf # u 65 )
    ^ 0
}
