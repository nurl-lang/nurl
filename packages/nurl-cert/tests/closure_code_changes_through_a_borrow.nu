// A closure whose code calls a function its stub takes to change a buffer through a borrow (`vec_reverse` of a Vec of Strings on its own local: a library function changing a parameter whose elements hold buffers, `libNoThruB` false) is through-changing code (ThruFn); its type's interface must say so too, or the code does not implement it.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ mk → ( @ ( Vec u ) ( Vec u ) ) {
    ^ \ ( Vec u ) p → ( Vec u ) {
        : ~ ( Vec String ) ws ( vec_new [String] )
        ( vec_push [String] ws ( string_from `x` ) )
        ( vec_reverse [String] ws )
        : ( Vec u ) r ( vec_new [u] )
        ( vec_push [u] r # u ( vec_len [u] p ) )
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
