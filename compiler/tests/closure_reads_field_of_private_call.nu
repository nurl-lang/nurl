// closure_reads_field_of_private_call.nu — in `. ( __mk ) xs` the `xs` is a field
// of what the call hands back. The type of a `__` function was not found, so the
// name was taken for the Vec outside, and the thread's closure moved it
// (AGORA-2114).
$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

: P { i xs i m }

@ __mk → P { ^ @ P { 4 5 } }

@ __mg [A] A a → P { ^ @ P { 6 5 } }

@ main → i {
    : ~ ( Vec i ) xs ( vec_new [i] )
    ( vec_push [i] xs 3 )
    : ( @ i ) f \ → i { ^ + . ( __mk ) xs . ( __mg [i] 1 ) xs }
    : i r ( f )
    ( vec_push [i] xs r )
    : !Thread ThreadErr t ( thread_spawn \ → v { ( nurl_println_int + . ( __mk ) xs . ( __mg [i] 1 ) xs ) } )
    ?? t { T h → { ( nurl_println_int ( thread_join h ) ) } F _ → {} }
    ( nurl_println_int ( vec_len [i] xs ) )
    ^ 0
}
