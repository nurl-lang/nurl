$ `stdlib/core/vec.nu`

: C { ( @ i ) f }

@ mk → C {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 )
    ^ @ C { \ → i { ^ ( vec_len [i] v ) } }
}

@ f b c C a C other → C {
    ^ ? c {
        : C m ( mk )
        ? c a m
    } { other }
}

@ main → i {
    : C x ( mk )
    : C y ( mk )
    : C r ( f T x y )
    : ( @ i ) g . r f
    ( nurl_println_int ( g ) )
    ^ 0
}
