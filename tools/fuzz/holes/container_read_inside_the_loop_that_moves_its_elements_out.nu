// map: §2.5 | A2 | rejected | - | AGORA-1073: the container read inside the loop that moves its elements out
// AGORA-1073 (closed): refused - `sum` walks every element of `t`, the ones the loop has passed among them, which are emptied slots (main c495f20: accepted, SEGV in rc_get on the second round)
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
    ( vec_push [( Rc i )] t ( rc_new [i] 6 ) )
    : ~ i n 0
    ~ x t {
        = n + n ( sum t )
        ( eat x )
    }
    ^ n
}
