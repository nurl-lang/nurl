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
// on a thread of its own while the others still work, so what it captures
// must be safe there, as for a thread. A second signal ends the program at
// once: code that hangs does not keep it alive.

$ `stdlib/core/mem.nu`

& `c` @ nurl_end_add in *u fn in *u env → i

// 1: it had not run and does not any more; it is the caller's to run.
& `c` @ nurl_end_remove i id → i

raw : AtEnd { i id ( @ v ) body }

unsafe % Send AtEnd {}

unsafe % Sync AtEnd {}

unsafe @ AtEnd_drop sink AtEnd h → v {
    ? != 0 ( nurl_end_remove . h id ) {
        : ( @ v ) run . h body
        ( run )
    } {}
}

unsafe @ at_end sink ( @ v ) body → AtEnd {
    ( mem_send_check [( @ v )] body `at_end` )
    : i id ( nurl_end_add # *u body 0 # *u body 1 )
    ^ @ AtEnd { id body }
}
