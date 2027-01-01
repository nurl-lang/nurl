// A program may end while fibers of its have not: a server that has answered
// its last request calls nurl_exit, and its loops wait for good. What their
// frames hold is held until the end and is no leak, whether a fiber waits, has
// not begun, or is running; a sanitized build has to see it so.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/time.nu`

: Held { ( Vec u ) bytes String name }

@ fill inout Held h i n → v {
    ( vec_push [u] . h bytes # u n )
    ( string_push_str . h name ` and something that makes it a longer text` )
}

// Holds something in each of `n` frames, the last of which waits for good.
@ wait_deep i n Atomic up ( Channel i ) never → i {
    : ~ Held h @ Held { ( vec_with_cap [u] 1000 ) ( string_from `held` ) }
    ( fill h n )
    ? > n 0 { ^ + ( wait_deep - n 1 up never ) ( vec_len [u] . h bytes ) } {}
    ( atomic_add up 1 )
    : ?i _got ( chan_recv [i] never )
    ^ ( string_len . h name )
}

@ main → i {
    ( runtime_init 2 )
    : Atomic up ( atomic_new 0 )
    : ( Channel i ) never ( chan_new [i] )
    : ~ i k 0
    ~ < k 4 {
        ( spawn_owned \ → v { : i _n ( wait_deep 5 up never ) } )
        = k + k 1
    }
    // the one that ends the program is alive itself, and holds a text
    ( spawn_owned \ → v {
        : String last ( string_from `the last request is answered` )
        ~ < ( atomic_load up ) 4 { ( sleep_ms 1 ) }
        ( spawn_owned \ → v { : i _n ( wait_deep 1 up never ) } )
        ( nurl_println ( string_data last ) )
        ( nurl_exit 0 )
    } )
    ( runtime_run )
    ^ 1
}
