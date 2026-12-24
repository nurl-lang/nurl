$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`

@ eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ main → i {
    : ( Vec u ) out ( vec_new [u] )
    : ( Vec i ) lens ( vec_new [i] )
    ( vec_push [i] lens 0 )
    : i n ( eat lens )
    ^ + n ( host_udp_reply 1 out lens )
}
