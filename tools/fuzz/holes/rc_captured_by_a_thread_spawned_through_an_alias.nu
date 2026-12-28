// rc_captured_by_a_thread_spawned_through_an_alias: AGORA-1606 — `th::thread_spawn` was no spawn to the thread rules: what its closure captures was not held to Send.
// map: §6.5 | A3 | rejected | - | AGORA-1606: an Rc crosses to a thread, thread.nu imported under an alias
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu` th

@ spin ( Rc i ) a → v { : ~ i k 0 ~ < k 200000 { : ( Rc i ) c ( rc_clone [i] a ) = k + k 1 } }

@ main → i {
    : ( Rc i ) a ( rc_new [i] 4 )
    : ( Rc i ) b ( rc_clone [i] a )
    ?? ( th::thread_spawn \ → v { ( spin b ) } ) { T t → { ( spin a ) ( th::thread_join t ) } F e → {} }
    ^ 0
}
