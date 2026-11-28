// A `: ~` cursor over a parameter, through a second cursor, named in a
// literal the function keeps and in an option it keeps: nurlc copies the
// parameter's value into each (agora #824, AGORA-1009).
$ `stdlib/core/vec.nu`

: H { ( Vec i ) items i n }

@ kept ( Vec i ) t → i {
    : ~ ( Vec i ) cur t
    : ~ ( Vec i ) c2 cur
    : H q @ H { c2 0 }
    : ?( Vec i ) o @ ?( Vec i ) { T cur }
    ^ + ( vec_len [i] . q items ) ?? o { T x → ( vec_len [i] x ) F → 0 }
}

@ main → i {
    : ~ ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 1 )
    : i n ( kept t )
    ( vec_push [i] t 2 )
    ( nurl_println_int + n ( vec_len [i] t ) )
    ^ 0
}
