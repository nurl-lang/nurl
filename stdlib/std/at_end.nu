// stdlib/std/at_end.nu — code that runs at the end, whichever way it comes.
//
//   : AtEnd _save ( at_end \ → v { ( save_state ) } )
//
// It runs once: when the scope of `_save` ends, or when the program does
// before that,
//   - because it calls exit,
//   - by SIGTERM, SIGINT or SIGHUP (on Windows Ctrl+C, or the console's
//     close), where the program has not set a handler of its own,
//   - by a panic that no `recover` catches.
//
// What a destructor releases needs none of this: the system takes back what
// a program leaves. It is for what must not be lost: data not written yet,
// a file to take away.
//
// At the program's end the newest runs first. After a signal the code runs
// on a thread of its own while the others still work, so what it captures is
// held to what a thread's is (Send and Sync). A second signal ends the program at
// once: code that hangs does not keep it alive.

$ `stdlib/core/mem.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/panic.nu`

& `c` @ nurl_end_add in *u fn in *u env → i

// 1: it had not run and does not any more. It is the caller's to run, and the
// program's end waits for nurl_end_done.
& `c` @ nurl_end_claim i id → i

& `c` @ nurl_end_done i id → v

raw : AtEnd { i id ( @ v ) body }

// SAFETY: (of both) neither field changes. Who runs the code, a scope or the
// program's end, is settled under the runtime's lock by `id`, once; and
// at_end takes no code whose captures may not go to another thread.
unsafe % Send AtEnd {}

// SAFETY: as Send, above.
unsafe % Sync AtEnd {}

// (However the code is left.)
: AtEndClaim { i id }

@ AtEndClaim_drop sink AtEndClaim c → v { ( nurl_end_done . c id ) }

// SAFETY: the runtime hands `id` to one caller, this or the program's end, so
// the code runs once; the claim is given back however the code is left.
unsafe @ AtEnd_drop sink AtEnd h → v {
    ? != 0 ( nurl_end_claim . h id ) {
        : AtEndClaim _c @ AtEndClaim { . h id }
        : ( @ v ) run . h body
        ( run )
    } {}
}

@ __at_end_run ( @ v ) body → v {
    ?? ( recover body ) {
        T _ → {}
        F e → { ( nurl_eprint `nurl: panic in at_end code: ` ) ( nurl_eprintln ( string_data . e msg ) ) }
    }
}

// SAFETY: the runtime takes a copy of the environment of its own before
// nurl_end_add returns, and calls the function with that one alone.
unsafe @ at_end sink ( @ v ) body → AtEnd {
    ( mem_send_check [( @ v )] body `at_end` )
    // (In an Arc, which only takes what two threads may have. The scope keeps a
    // copy of its own: it may be cut off by exit, with nothing to give back.)
    : ( @ v ) own ( mem_dup body )
    : ( Arc ( @ v ) ) kept ( arc_new [( @ v )] body )
    : ( @ v ) last \ → v { ( __at_end_run ( arc_get [( @ v )] kept ) ) }
    : i id ( nurl_end_add # *u last 0 # *u last 1 )
    ^ @ AtEnd { id own }
}
