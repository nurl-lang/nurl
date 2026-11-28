// A `Vec` parameter named in a literal the function keeps: nurlc copies it
// there, so the literal owns its copy and the caller keeps its value
// (AGORA-1009). The translation fills a fresh `Vec` from the parameter's
// elements, a loop of `.at` and `.push`.
$ `stdlib/core/vec.nu`

: H { ( Vec i ) items i n }

@ kept ( Vec i ) t → i {
    : H q @ H { t 7 }
    ^ + ( vec_len [i] . q items ) . q n
}

@ main → i {
    : ~ ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 1 )
    : i n ( kept t )
    ( vec_push [i] t 2 )
    ( nurl_println_int + n ( vec_len [i] t ) )
    ^ 0
}
