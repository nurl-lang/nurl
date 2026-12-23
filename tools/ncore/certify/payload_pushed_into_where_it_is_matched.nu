// (AGORA-1351) A push into a payload a match lends, of the function's own
// option: a change through a borrow, as the payload is one. The function
// is handed a part of its caller's value and changes only its own.
$ `stdlib/core/vec.nu`

@ mk ( Vec i ) seed → i {
    : ~ i n 0
    : ?( Vec i ) o @ ?( Vec i ) { T ( vec_new [i] ) }
    ?? o {
        T r → {
            ( vec_push [i] r 1 )
            ( vec_push [i] r 2 )
            = n ( vec_len [i] r )
        }
        F _ → {}
    }
    ^ n
}

@ main → i {
    : ?( Vec i ) v @ ?( Vec i ) { T ( vec_new [i] ) }
    ?? v {
        T p → {
            ( vec_push [i] p 3 )
            ^ - ( mk p ) + 1 ( vec_len [i] p )
        }
        F _ → {}
    }
    ^ 1
}
