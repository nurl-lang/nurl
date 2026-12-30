// (AGORA-2055) The copy of a `Trio` has two `Num`s to copy, each by code of its own that may
// panic: the first is in the panic journal till the second is made, and the `String` comes last.
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: Num { ( Rc i ) c i n }

@ Num_share Num x → Num {
    ? > . x n 0 { ( panic `no copy` ) } {}
    ^ @ Num { ( rc_clone [i] . x c ) . x n }
}

@ Num_drop sink Num x → v {}

: Trio { Num a String s Num b }

@ dup Trio d → i {
    : Trio e ( mem_dup d )
    ^ ( string_len . e s )
}

@ main → i {
    : Trio d @ Trio { @ Num { ( rc_new [i] 1 ) 0 } ( string_from `s` ) @ Num { ( rc_new [i] 1 ) 1 } }
    ?? ( recover \ → v { : i _ ( dup d ) } ) { T u → {} F e → {} }
    ^ 0
}
