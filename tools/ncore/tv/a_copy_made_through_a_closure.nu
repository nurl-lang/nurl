// (AGORA-2051) The copy of `d` copies its closure's environment, and the runtime does that: it runs
// the environment's own copy, which copies the `Duo`. So that copy runs under the `recover` too,
// and its `Num`'s may panic with the `String` made. `pair` makes a `Duo` with a `Num` that may not
// come: its `String` is in the panic journal by then.
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/panic.nu`

: Num { ( Rc i ) c i n }

@ num i n → Num {
    ? > n 1 { ( panic `no Num` ) } {}
    ^ @ Num { ( rc_new [i] 1 ) n }
}

@ Num_share Num x → Num {
    ? > . x n 0 { ( panic `no copy` ) } {}
    ^ @ Num { ( rc_clone [i] . x c ) . x n }
}

@ Num_drop sink Num x → v {}

: Duo { String a Num b }

: Cl { ( @ i i ) f i n }

@ pair i n → Duo { ^ @ Duo { ( string_from `a` ) ( num n ) } }

@ made sink Duo d → ( @ i i ) { ^ \ i x → i { ^ + x ( string_len . d a ) } }

@ dup Cl d → i {
    : Cl e ( mem_dup d )
    ^ . e n
}

@ main → i {
    : Cl d @ Cl { ( made ( pair 1 ) ) 1 }
    ?? ( recover \ → v { : i _ ( dup d ) : Duo p ( pair 2 ) } ) { T u → {} F e → {} }
    ^ 0
}
