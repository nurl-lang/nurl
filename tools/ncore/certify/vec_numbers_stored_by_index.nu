$ `stdlib/core/vec.nu`

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 0 ) ( vec_push [i] v 0 )
    ( vec_put [i] v 0 4 )
    : b ok ( vec_set [i] v 1 5 )
    ? ok { ^ + ( vec_at [i] v 0 ) ( vec_at [i] v 1 ) } {}
    ^ 0
}
