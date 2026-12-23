// (AGORA-1351) A push through a cursor over a local buffer: a change
// through the borrow the cursor is; its owner is read after it.
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec i ) t ( vec_new [i] )
    ( vec_push [i] t 1 )
    : ~ ( Vec i ) cur t
    ( vec_push [i] cur 2 )
    ( vec_push [i] cur 3 )
    ^ - ( vec_len [i] t ) 3
}
