// (AGORA-2055) A closure with a `String` and a `Num`, whose copy may panic: the new environment
// is held by the runtime, and the `String` copied into it by the panic journal, in its place.
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: Num { ( Rc i ) c i n }

@ Num_share Num x → Num {
    ? > . x n 0 { ( panic `no copy` ) } {}
    ^ @ Num { ( rc_clone [i] . x c ) . x n }
}

@ Num_drop sink Num x → v {}

: Cl { ( @ i i ) f i n }

@ made sink String a sink Num b → ( @ i i ) { ^ \ i x → i { ^ + + x ( string_len a ) . b n } }

@ dup Cl d → i {
    : Cl e ( mem_dup d )
    ^ . e n
}

@ main → i {
    : Cl d @ Cl { ( made ( string_from `a` ) @ Num { ( rc_new [i] 1 ) 1 } ) 1 }
    ?? ( recover \ → v { : i _ ( dup d ) } ) { T u → {} F e → {} }
    ^ 0
}
