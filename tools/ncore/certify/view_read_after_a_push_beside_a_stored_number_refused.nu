// (AGORA-2258) The same with a push beside the store: the buffer that is viewed
// may move, so the read after the call is refused.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Part { ( Vec i ) scale ( Vec i ) seen i n }

@ note Part p i k → i {
    : i was ( vec_at [i] . p seen k )
    ( vec_put [i] . p seen k + was 1 )
    ( vec_push [i] . p scale was )
    ^ was
}

@ twice Part p → i { ^ + ( note p 0 ) ( note p 0 ) }

@ fit Part p → i {
    : ( Slice i ) scales ( slice_from_vec [i] . p scale )
    : i a ( twice p )
    ^ + a ( slice_len [i] scales )
}

@ main → i {
    : Part p @ Part { ( vec_new [i] ) ( vec_new [i] ) 0 }
    ( vec_push [i] . p scale 4 )
    ( vec_push [i] . p seen 0 )
    ^ - ( fit p ) 2
}
