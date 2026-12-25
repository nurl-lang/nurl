// A `sink` parameter is its function's own: a thread's or a fiber's closure
// takes it over as it takes a binding of the function, under its own name and
// under a second one. Left with the function too, a Cell or a Bitset had two
// owners at the crossing check, which panics (AGORA-1778).
$ `stdlib/std/thread.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/bitset.nu`
$ `stdlib/core/cell.nu`

@ on_a_thread sink Cell c → v {
    ?? ( thread_spawn \ → v { ( nurl_println_int ( cell_size c ) ) } ) { T t → { ( thread_join t ) } F _ → {} }
}

@ under_a_second_name sink Cell c0 → v {
    : Cell c c0
    ?? ( thread_spawn \ → v { ( nurl_println_int ( cell_size c ) ) } ) { T t → { ( thread_join t ) } F _ → {} }
}

@ on_a_fiber sink Cell c → v {
    ( spawn \ → v { ( nurl_println_int ( cell_size c ) ) } )
    ( runtime_run )
}

@ bits_on_a_thread sink Bitset b → v {
    ( bitset_set b 3 )
    ?? ( thread_spawn \ → v { ( nurl_println_int ? ( bitset_test b 3 ) ( bitset_nbits b ) 0 ) } ) { T t → { ( thread_join t ) } F _ → {} }
}

@ bits_on_a_fiber sink Bitset b → v {
    ( spawn \ → v { ( nurl_println_int ( bitset_nbits b ) ) } )
    ( runtime_run )
}

@ in_one_arm sink Cell c b go → v {
    ? go {
        ?? ( thread_spawn \ → v { ( nurl_println_int ( cell_size c ) ) } ) { T t → { ( thread_join t ) } F _ → {} }
    } { ( nurl_println `not spawned` ) }
}

@ by_a_named_closure sink Cell c → v {
    : ( @ v ) work \ → v { ( nurl_println_int ( cell_size c ) ) }
    ?? ( thread_spawn work ) { T t → { ( thread_join t ) } F _ → {} }
}

@ main → i {
    ( on_a_thread ( cell_new 8 ) )
    ( under_a_second_name ( cell_new 16 ) )
    ( on_a_fiber ( cell_new 24 ) )
    ( bits_on_a_thread ( bitset_new 64 ) )
    ( bits_on_a_fiber ( bitset_new 128 ) )
    ( in_one_arm ( cell_new 32 ) T )
    ( in_one_arm ( cell_new 32 ) F )
    ( by_a_named_closure ( cell_new 40 ) )
    ^ 0
}
