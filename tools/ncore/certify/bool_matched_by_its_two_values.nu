// (AGORA-1573) A match on a bool, by `T` and `F` in either order or by one
// of them and `_`: a choice of its arms, each freeing what it made.
$ `stdlib/core/vec.nu`

@ grow b more ( Vec i ) seed → i {
    : ( Vec i ) v ( vec_new [i] )
    ?? more {
        F → { ( vec_push [i] v 1 ) }
        T → {
            : ( Vec i ) w ( vec_new [i] )
            ( vec_push [i] w 2 )
            ( vec_push [i] v ( vec_len [i] w ) )
            ( vec_push [i] v ( vec_len [i] seed ) )
        }
    }
    : b two > ( vec_len [i] v ) 1
    ^ ?? two { T → 2 _ → 1 }
}

@ main → i {
    : ( Vec i ) s ( vec_new [i] )
    ^ - + ( grow F s ) ( grow T s ) 3
}
