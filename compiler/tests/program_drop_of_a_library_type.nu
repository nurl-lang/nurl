// A program's own `% Drop` for a type the standard library declares (a
// `Mutex`) is the program's code: a handle whose state holds such a value
// is not marked `s` (__lsc_walk asks the file of the `% Drop` itself,
// `dropfile##`, not the type's; core_ir.sh asks it; AGORA-1304).
$ `stdlib/std/thread.nu`
$ `stdlib/std/rc.nu`

% Drop Mutex {
    @ drop Mutex m → v { ( nurl_print `dropped\n` ) }
}

@ main → i {
    : ( Rc Mutex ) r ( rc_new [Mutex] ( mutex_new ) )
    ^ 0
}
