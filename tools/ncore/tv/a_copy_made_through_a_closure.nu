// (AGORA-2051) The copy of `d` copies its closure's environment, and the runtime does that: it runs
// the environment's own copy, which copies the `Duo`. So that copy runs under the `recover` too,
// and its `Num`'s may panic with the `String` made. `pair` makes a `Duo` with a `Num` that may not
// come: its `String` is in the panic journal by then. And the runtime has a new environment, or a
// new `Vec` (`Many`), in hand where the copy of a part of it stops; not where none may (`named`).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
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

: Many { ( Vec Num ) v i n }

@ pair i n → Duo { ^ @ Duo { ( string_from `a` ) ( num n ) } }

@ made sink Duo d → ( @ i i ) { ^ \ i x → i { ^ + x ( string_len . d a ) } }

@ named sink String a → ( @ i i ) { ^ \ i x → i { ^ + x ( string_len a ) } }

@ dup Cl d → i {
    : Cl e ( mem_dup d )
    ^ . e n
}

@ dups Many d → i {
    : Many e ( mem_dup d )
    ^ . e n
}

@ main → i {
    : Cl d @ Cl { ( made ( pair 1 ) ) 1 }
    : Cl s @ Cl { ( named ( string_from `b` ) ) 1 }
    : ( Vec Num ) v ( vec_new [Num] )
    ( vec_push [Num] v ( num 1 ) )
    : Many m @ Many { v 1 }
    ?? ( recover \ → v { : i _ + ( dup s ) ( dup d ) } ) { T u → {} F e → {} }
    ?? ( recover \ → v { : i _ ( dups m ) } ) { T u → {} F e → {} }
    ?? ( recover \ → v { : Duo p ( pair 2 ) } ) { T u → {} F e → {} }
    ^ 0
}
