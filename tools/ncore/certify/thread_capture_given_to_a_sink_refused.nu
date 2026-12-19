// (AGORA-1359 follow-up task, ID pending) A spawned closure captures a handle
// and hands it to a parameter the callee takes over (`sink Mutex m` here).
// The translator models a closure's capture as a borrow (`.inp`), which the A2
// model cannot type against a `sink` parameter: the body's typing check
// (checkXT) refuses it, and the verified checker refuses the term
// (C.certOK3BA false). The program itself is memory-safe — nurlc accepts it,
// and the capture moves into the closure's environment at the spawn — so this
// refusal documents a model gap, not a program error: A2 has no construct for
// moving a capture out of its environment into a `sink` parameter. A control
// that passes the capture to a plain by-value parameter (an all-`.inp` chain)
// is accepted. When the model gains that construct, this program should be
// accepted and this entry moved out of the _refused corpus.
$ `stdlib/std/thread.nu`

@ main → i {
    : Mutex m ( mutex_new )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( Mutex_drop m ) } )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
