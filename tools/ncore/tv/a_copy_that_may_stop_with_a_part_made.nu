// (AGORA-2051, AGORA-2055) A `Num` makes its copies by code of its own, which panics on some runs.
// The copy of a `Duo`, or of an `Oud`, makes the `Num` first: no `String` is in hand then.
// selftest.sh reads both, and has `Duo`'s make its `String` first, which would be lost under a
// `recover`, and `Oud`'s make its two parts before it puts one in.
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: Num { ( Rc i ) c i n }

@ Num_share Num x → Num {
    ? > . x n 0 { ( panic `no copy` ) } {}
    ^ @ Num { ( rc_clone [i] . x c ) . x n }
}

@ Num_drop sink Num x → v {}

: Duo { String a Num b }

: Oud { Num b String a }

@ both Duo d Oud o → i {
    : Oud p ( mem_dup o )
    : Duo e ( mem_dup d )
    ^ + ( string_len . p a ) ( string_len . e a )
}

@ main → i {
    : Duo d @ Duo { ( string_from `a` ) @ Num { ( rc_new [i] 1 ) 1 } }
    : Oud o @ Oud { @ Num { ( rc_new [i] 1 ) 0 } ( string_from `b` ) }
    ?? ( recover \ → v { : i _ ( both d o ) } ) { T u → {} F e → {} }
    ^ 0
}
