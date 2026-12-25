// diag_closure_holder_given_away_read_after.nu — the caller of a function that
// puts its parameter into the literal it returns has given the value away, also
// where the value owns nothing but a closure's environment. (AGORA-1823)

$ `stdlib/core/vec.nu`

: Ch { ( @ i ) f }

: Cx { ( Vec i ) b Ch w }

@ mk → Ch { : ( Vec i ) v ( vec_new [i] ) ^ @ Ch { \ → i { ^ ( vec_len [i] v ) } } }

@ around Ch c → Cx { ^ @ Cx { ( vec_new [i] ) c } }

@ main → i {
    : Ch q ( mk )
    : Cx a ( around q )
    : Cx b ( around q )
    ( nurl_println_int + ( vec_len [i] . a b ) ( vec_len [i] . b b ) )
    ^ 0
}
