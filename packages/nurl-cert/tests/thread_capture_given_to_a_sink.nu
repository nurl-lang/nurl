// (AGORA-1368) A spawned closure captures a handle and hands it to a
// parameter the callee takes over (`sink`): `Mutex_drop` takes `m` over.
// The capture moves into the closure's environment at the spawn and out
// of it, into the callee, at the one run — the environment is an option of
// the capture, the code takes it `inout .replace` and takes the capture
// out (A2's `takeS`; a second take panics, as nurlc's later run does), and
// the spawn wrapper calls the code with `callcE` through an interface that
// takes the receiver `inout .replace` at class `send` (the `send:take:`
// key). Before AGORA-1368 the translator gave the run-once interface class
// `any` and the wrapper called it with `callc`, which the checker refused
// (C.certOK3BA false): no interface key said receiver `inout .replace` AND
// class `send`, and the wrapper never emitted `callcE`. `mutex_new` and
// `Mutex_drop` are assumed (their bodies are not translated), so the
// certificate is conditional. The by-value control, `cap_sink.nu`'s shape
// (a capture passed through `.inp` parameters only), is accepted as
// before.
$ `stdlib/std/thread.nu`

@ main → i {
    : Mutex m ( mutex_new )
    : !Thread ThreadErr r ( thread_spawn_owned \ → v { ( Mutex_drop m ) } )
    ^ ?? r { T t → ( thread_join t ) F _ → 1 }
}
