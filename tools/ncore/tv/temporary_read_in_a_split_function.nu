// D0d through the split (AGORA-1165): `g` borrows a Vec and loops, so
// nurlc writes its body as `g.ctl`; the temporary `mk`'s result, read by
// `look` and never moved by the core IR, is protected in `g`, so in the
// body that `g.ctl` is
$ `stdlib/core/vec.nu`

@ look ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ mk i n → ( Vec i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ v
}

@ g ( Vec i ) w i n → i {
    : ~ i s ( look ( mk n ) )
    : ~ i k 0
    ~ < k ( vec_len [i] w ) {
        = s + s ( vec_at [i] w k )
        = k + k 1
    }
    ^ + s ( eat ( mk n ) )
}

@ main → i {
    : ~ ( Vec i ) w ( vec_new [i] )
    ( vec_push [i] w 4 )
    ^ ( g w 3 )
}
