// rc_captured_by_a_thread_library_under_an_alias: AGORA-1606 — an Rc whose module was imported under an alias (`r::Rc`) was no Rc to the thread rules: two threads changed its count, which is not atomic.
// map: §6.5 | A3 | rejected | - | AGORA-1606: an Rc crosses to a thread, rc.nu imported under an alias
$ `stdlib/std/rc.nu` r
$ `stdlib/std/thread.nu`

@ spin ( r::Rc i ) a → v { : ~ i k 0 ~ < k 200000 { : ( r::Rc i ) c ( r::rc_clone [i] a ) = k + k 1 } }

@ main → i {
    : ( r::Rc i ) a ( r::rc_new [i] 4 )
    : ( r::Rc i ) b ( r::rc_clone [i] a )
    ?? ( thread_spawn \ → v { ( spin b ) } ) { T t → { ( spin a ) ( thread_join t ) } F e → {} }
    ^ 0
}
