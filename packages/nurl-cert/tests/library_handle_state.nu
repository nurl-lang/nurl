// (AGORA-1304) A handle of the standard library whose state holds nothing
// of the program's own (a `Mutex`: nurlc's `s`, __core_lib_state) is A2's
// share of a lock block whose payload only the library sees (`.lk .int`,
// AGORA-1639: two threads may use its shares at once). A
// share is a call the IR shows (`Mutex_share`), each share is dropped once,
// and the library's functions on it are assumed (conditional). Before, the
// payload was translated, and its library destructor refused the program.
$ `stdlib/std/thread.nu`

@ hold Mutex m → i {
    ( mutex_lock m )
    ( mutex_unlock m )
    ^ 1
}

@ main → i {
    : Mutex m ( mutex_new )
    : Mutex m2 ( Mutex_share m )
    ^ - + ( hold m ) ( hold m2 ) 2
}
