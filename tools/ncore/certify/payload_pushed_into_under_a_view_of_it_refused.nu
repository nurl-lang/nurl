// (AGORA-1351) A payload pushed into while a slice of it is held, then
// read: the push may move the buffer.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ?( Vec i ) o @ ?( Vec i ) { T ( vec_new [i] ) }
    ?? o {
        T r → {
            ( vec_push [i] r 1 )
            : ( Slice i ) v ( slice_from_vec [i] r )
            ( vec_push [i] r 2 )
            ^ - ( slice_len [i] v ) 1
        }
        F _ → {}
    }
    ^ 0
}
