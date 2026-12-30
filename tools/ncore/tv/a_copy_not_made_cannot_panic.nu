// A value taken out of an option and pushed: it is copied only where its slot does not own it. The
// copy may panic, and none is made here.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Num { i n String s }

@ Num_share Num x → Num { ? == . x n 3 { ( panic `no copy` ) } {} ^ @ Num { . x n ( string_clone . x s ) } }

@ Num_drop sink Num x → v { ? > . x n 99 { ( nurl_println `big` ) } {} }

@ make i n → ?Num { ? > n 0 { ^ @ ?Num { T @ Num { n ( string_from `a` ) } } } {} ^ @ ?Num { F } }

@ keep inout ( Vec Num ) v i n → i {
    ?? ( make n ) {
        T x → {
            : i k . x n
            ( vec_push [Num] v x )
            ^ k
        }
        F → { ^ 0 }
    }
}

@ main → i {
    : ~ ( Vec Num ) v ( vec_new [Num] )
    ?? ( recover \ → v { ( nurl_println_int ( keep v 3 ) ) } ) { T u → {} F e → { ( nurl_println `stopped` ) } }
    ^ 0
}
