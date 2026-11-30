// map: §2.5 | A2 | rejected | - | AGORA-1073: a closure that captured the container, called after a loop moved its elements out
// AGORA-1073 (closed): refused - every borrow of `t` ends where the loop that takes it over starts, the closure's capture among them (main c495f20: accepted, SEGV in rc_get inside the closure)
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ eat sink ( Rc i ) r → v {}

@ sum ( Vec ( Rc i ) ) v → i {
    : ~ i n 0
    ~ y v { = n + n ( rc_get [i] y ) }
    ^ n
}

@ main → i {
    : ( Vec ( Rc i ) ) t ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] t ( rc_new [i] 5 ) )
    : ( @ i ) f \ → i { ^ ( sum t ) }
    ~ x t { ( eat x ) }
    ^ ( f )
}
