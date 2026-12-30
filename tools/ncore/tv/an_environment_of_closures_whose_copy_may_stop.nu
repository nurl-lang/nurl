// (AGORA-2055) The environment of `made`'s closure holds two closures of several parameters each,
// and copying either copies its own environment, where a `Num`'s copy may panic. So the first one
// copied is in the panic journal while the second is made; its type, a function's, is written
// with blanks in it.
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

@ leaf sink Num b → ( @ String String i ) { ^ \ String x i k → String { ^ ( string_from ? > + k . b n 0 `p` ( string_data x ) ) } }

@ made sink ( @ String String i ) a sink ( @ String String i ) b → ( @ i i ) {
    ^ \ i x → i { ^ + x ( string_len ( a ( b ( string_from `q` ) x ) x ) ) }
}

@ dup Cl d → i {
    : Cl e ( mem_dup d )
    ^ . e n
}

@ main → i {
    : Cl d @ Cl { ( made ( leaf @ Num { ( rc_new [i] 1 ) 0 } ) ( leaf @ Num { ( rc_new [i] 1 ) 1 } ) ) 1 }
    ?? ( recover \ → v { : i _ ( dup d ) } ) { T u → {} F e → {} }
    ^ 0
}
