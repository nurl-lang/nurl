$ `stdlib/core/vec.nu`

: S { ( Vec i ) v i n }

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 0 )
    : S s @ S { v 1 }
    ( vec_put [i] v 0 2 )
    ^ 0
}
