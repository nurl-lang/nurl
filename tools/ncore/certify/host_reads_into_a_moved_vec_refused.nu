$ `stdlib/core/vec.nu`
$ `stdlib/std/hostio.nu`

@ eat sink ( Vec u ) v → i { ^ ( vec_len [u] v ) }

@ main → i {
    : ( Vec u ) buf ( vec_new [u] )
    ( vec_push [u] buf 0 )
    : i f ( host_file_open `x` )
    : i n ( eat buf )
    ^ + n ( host_read f buf 0 1 )
}
