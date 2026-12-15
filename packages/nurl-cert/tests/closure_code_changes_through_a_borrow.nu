// A closure whose code calls a function that changes a buffer through a borrow (`bytes_push_u32_be` on its own local) is through-changing code (ThruFn); its type's interface must say so too, or the code does not implement it.
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`

@ mk → ( @ ( Vec u ) ( Vec u ) ) {
    ^ \ ( Vec u ) p → ( Vec u ) {
        : ( Vec u ) r ( vec_new [u] )
        ( bytes_push_u32_be r # u32 ( vec_len [u] p ) )
        ^ r
    }
}

@ main → i {
    : ( @ ( Vec u ) ( Vec u ) ) f ( mk )
    : ( Vec u ) a ( vec_new [u] )
    ( vec_push [u] a 7 )
    : ( Vec u ) b ( f a )
    ( nurl_print_int ( vec_len [u] b ) ) ( nurl_print `\n` )
    ^ 0
}
