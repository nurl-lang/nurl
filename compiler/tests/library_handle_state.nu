// A handle of the standard library whose state holds nothing of the
// program's own (a `Mutex`, the `( Shared MutexImpl )` inside it) is marked
// `s` on its `ty` line (__core_lib_state): nurl-cert reads it as a share of
// a cell whose payload only the library sees. An `Rc` of a struct the
// program wrote is not: its state is the program's (core_ir.sh asks both;
// AGORA-1304).
$ `stdlib/std/thread.nu`
$ `stdlib/std/rc.nu`

: Tally { i n }

@ main → i {
    : Mutex m ( mutex_new )
    : ( Rc Tally ) r ( rc_new [Tally] @ Tally { 0 } )
    ^ 0
}
