// map: §2.5 | A2 | rejected | - | AGORA-1073: the container handed back after a loop moved its elements out
// AGORA-1073 (closed): refused - `t` is moved by the loop that took it over, so it cannot be returned with its emptied slots (main c495f20: accepted, the caller read an element through a null block)
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ eat sink ( Rc i ) r → v {}

@ drained → ( Vec ( Rc i ) ) {
    : ( Vec ( Rc i ) ) t ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] t ( rc_new [i] 5 ) )
    ~ x t { ( eat x ) }
    ^ t
}

@ main → i {
    : ( Vec ( Rc i ) ) t ( drained )
    : ~ i n 0
    ~ y t { = n + n ( rc_get [i] y ) }
    ^ n
}
