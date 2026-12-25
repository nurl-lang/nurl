// (AGORA-1840) A spawned closure gives two captures to `sink` parameters, and
// the function that made it uses one of them after that: the environment owns
// it. nurlc refuses the program, and so does the checker.
$ `stdlib/std/thread.nu`

@ main → i {
    : Mutex m ( mutex_new )
    : Mutex n ( mutex_new )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( Mutex_drop m ) ( Mutex_drop n ) } )
    ( Mutex_drop n )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
