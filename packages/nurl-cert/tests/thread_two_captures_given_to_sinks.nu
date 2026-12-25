// (AGORA-1368, AGORA-1840) A spawned closure gives two captures to `sink`
// parameters, one in its first statement: each is an option of its own in the
// closure's environment. Accepted, on the premises of the library's functions.
$ `stdlib/std/thread.nu`

@ main → i {
    : Mutex m ( mutex_new )
    : Mutex n ( mutex_new )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( Mutex_drop m ) ( Mutex_drop n ) } )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
