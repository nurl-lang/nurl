// A temporary handed to a call that panics under a `recover`: nurlc registers
// it with the panic journal for the call, and it is released after it by
// value. The journal slot owns nothing (AGORA-1573).
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

@ mk → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ^ v
}

@ boom ( Vec i ) a i k → i {
    ? > k 2 { ( panic `too big` ) } {}
    ^ ( vec_len [i] a )
}

@ main → i {
    : !v PanicInfo r ( recover \ → v { : i _n ( boom ( mk ) 5 ) } )
    ?? r { T _ → { ^ 1 } F _ → {} }
    ^ 0
}
