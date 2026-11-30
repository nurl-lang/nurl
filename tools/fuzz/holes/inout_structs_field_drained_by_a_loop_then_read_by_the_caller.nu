// map: §2.5 | A2 | rejected | - | AGORA-1073: an inout struct's Vec field drained by the callee's loop, read by the caller
// AGORA-1073 (closed): refused in `drain` - `h` is the caller's, and it would get `. h items` back with emptied elements (main c495f20: accepted, SEGV in the caller's rc_get)
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: H { ( Vec ( Rc i ) ) items }

@ eat sink ( Rc i ) r → v {}

@ drain inout H h → v {
    ~ x . h items { ( eat x ) }
}

@ main → i {
    : ~ H h @ H { ( vec_new [( Rc i )] ) }
    ( vec_push [( Rc i )] . h items ( rc_new [i] 5 ) )
    ( drain h )
    : ~ i n 0
    ~ y . h items { = n + n ( rc_get [i] y ) }
    ^ n
}
