$ `stdlib/core/vec.nu`

@ fill inout ( Vec i ) v i n → v {
    : ~ i k 0
    ~ < k n {
        ( vec_put [i] v k * k k )
        = k + k 1
    }
}

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 0 ) ( vec_push [i] v 0 ) ( vec_push [i] v 0 )
    ( fill v 3 )
    : b ok ( vec_set [i] v 1 7 )
    : b past ( vec_set [i] v 9 1 )
    : i x 5
    ( vec_put [i] v 0 x )
    ? & ok ! past { ^ + ( vec_at [i] v 0 ) ( vec_at [i] v 1 ) } {}
    ^ 1
}
