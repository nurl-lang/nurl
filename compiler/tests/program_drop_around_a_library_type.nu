// A program's own `% Drop` is the program's code, whatever it releases: a
// handle whose state holds a value with one (here a struct around the
// library's `Mutex`) is not marked `s` (__lsc_walk asks the file of the
// `% Drop` itself, `dropfile##`; core_ir.sh asks it; AGORA-1304).
$ `stdlib/std/thread.nu`
$ `stdlib/std/rc.nu`

: Guarded { Mutex m }

% Drop Guarded {
    @ drop Guarded g → v { ( nurl_print `dropped\n` ) }
}

@ main → i {
    : ( Rc Guarded ) r ( rc_new [Guarded] @ Guarded { ( mutex_new ) } )
    ^ 0
}
