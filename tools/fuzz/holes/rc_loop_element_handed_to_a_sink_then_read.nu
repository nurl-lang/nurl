// map: §2.5 | A2 | rejected | - | AGORA-1073: an Rc element a loop handed to a sink, read by a second loop over the Vec
// AGORA-1073 (closed): refused - the emptied slot is no Rc at all: zero bytes, read through a null block (main c495f20: accepted, SEGV in rc_get; the same for an Arc, a Deque and a HashMap element)
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

@ eat sink ( Rc i ) r → v {}

@ main → i {
    : ( Vec ( Rc i ) ) t ( vec_new [( Rc i )] )
    ( vec_push [( Rc i )] t ( rc_new [i] 5 ) )
    ~ x t { ( eat x ) }
    : ~ i n 0
    ~ y t { = n + n ( rc_get [i] y ) }
    ^ n
}
