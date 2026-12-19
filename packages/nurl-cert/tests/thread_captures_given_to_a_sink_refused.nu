// (AGORA-1368, negative control) Two captures given to `sink` parameters
// in one spawned closure. The run-once modeling (AGORA-1054) covers a
// closure whose ONE capture is its whole environment, taken out of an
// option; two captures are a struct the code only lends (`.inp`), so
// handing either to a `sink` parameter stays refused (C.certOK3BA false) —
// the fix did not weaken the checker to admit capture moves it cannot
// model. nurlc accepts the program (each capture moves out once, the
// closure runs once), so the refusal is the model's boundary, not a
// program error; certifying it needs a run-once environment of several
// captures, which A2 does not have yet.
$ `stdlib/std/thread.nu`

@ main → i {
    : Mutex m ( mutex_new )
    : Mutex n ( mutex_new )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( Mutex_drop m ) ( Mutex_drop n ) } )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
