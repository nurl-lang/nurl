$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`

@ serve i sk ( Vec u ) buf ( Vec i ) lens ( Vec u ) peers → i {
    : i n ( host_udp_recv sk buf 512 lens peers )
    ^ ? > n 0 ( host_udp_reply sk buf lens ) 0
}

@ main → i {
    : ( Vec u ) buf ( vec_new [u] )
    ( vec_push [u] buf 0 )
    : ( Vec i ) lens ( vec_new [i] )
    ( vec_push [i] lens 0 )
    : ( Vec u ) peers ( vec_new [u] )
    ( vec_push [u] peers 0 )
    : i sk ( host_udp_open `127.0.0.1` 0 F )
    : ~ i rounds 3
    ~ > rounds 0 {
        : i _n ( serve sk buf lens peers )
        = rounds - rounds 1
    }
    : i _c ( host_close sk )
    ^ ( vec_len [u] buf )
}
