// arc_payload_grown_by_two_threads_library_under_an_alias: AGORA-1606 — the payload of an `a::Arc` was not taken for frozen: two threads grew the one Vec in it, a double free.
// map: §6.5 | A3 | rejected | - | AGORA-1606: an Arc's payload changed in place, arc.nu imported under an alias
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu` a
$ `stdlib/std/thread.nu`

@ grow ( a::Arc ( Vec i ) ) x → v {
    : ~ i k 0
    ~ < k 200000 { ( vec_push [i] ( a::arc_get [( Vec i )] x ) k ) = k + k 1 }
}

@ main → i {
    : ( a::Arc ( Vec i ) ) x ( a::arc_new [( Vec i )] ( vec_new [i] ) )
    : ( a::Arc ( Vec i ) ) y ( a::arc_clone [( Vec i )] x )
    ?? ( thread_spawn \ → v { ( grow y ) } ) { T t → { ( grow x ) ( thread_join t ) } F e → {} }
    ^ 0
}
