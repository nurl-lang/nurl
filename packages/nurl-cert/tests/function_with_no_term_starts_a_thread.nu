// AGORA-1644: the function with no term starts a thread, so the claims are
// A3's, over whatever the code past the program's own spawns, beside a
// global set at start.
$ `stdlib/core/vec.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/thread.nu`

@ made → ( Channel i ) { ^ ( chan_new [i] ) }

: ( Channel i ) g ( made )

unsafe @ raw_of * u p → *u {
    ?? ( thread_spawn \ → v { ( nurl_print `t\n` ) } ) {
        T t → ( thread_join t )
        F _ → {}
    }
    ^ p
}

@ doubled ( Vec i ) v → ( Vec i ) {
    : ( @ i i ) twice \ i x → i { ^ * 2 x }
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] v ) {
        ( vec_push [i] out ( twice ( vec_at [i] v k ) ) )
        = k + k 1
    }
    ^ out
}

unsafe @ main → i {
    : *u _p ( raw_of # *u `x` )
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 4 )
    ( nurl_println_int ( vec_at [i] ( doubled v ) 0 ) )
    ^ 0
}
