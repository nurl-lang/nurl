// vec_read_after_a_function_handed_it_to_a_thread_in_a_closure: `serve` takes its
// parameter over without the word `sink`: the thread's closure captured it.
// AGORA-1830: nurlc refuses it; nurl-cert read `serve` as one that only reads.
// map: §6.5 | A3 | rejected | - | a Vec read after a function that hands it to a thread it joins, in a closure
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

@ serve ( Vec i ) names → v {
    : ( @ v ) job \ → v { ( nurl_println_int ( vec_at [i] names 0 ) ) }
    ?? ( thread_spawn job ) { T th → { : i _r ( thread_join th ) } F _ → {} }
}

@ main → i {
    : ~ ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 7 )
    ( serve t )
    ( nurl_println_int ( vec_len [i] t ) )
    ^ 0
}
