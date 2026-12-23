// A part of a value handed to a function that changes it, twice, and an
// owner handed to the same function (AGORA-1528): each call writes the
// parameter's handle back to its argument, so the part lives on after it;
// the owner is lent for the call.
$ `stdlib/core/vec.nu`

@ add ( Vec i ) v i x → v {
    ( vec_push [i] v x )
}

@ sum ( Vec i ) v → i {
    : ~ i s 0
    : ~ i j 0
    ~ < j ( vec_len [i] v ) {
        = s + s ( vec_at [i] v j )
        = j + j 1
    }
    ^ s
}

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    : ?( Vec i ) o @ ?( Vec i ) { T a }
    : ( Vec i ) w ( vec_new [i] )
    ( add w 1 )
    ?? o {
        T r → {
            ( add r 7 )
            ( add r 8 )
            ( add w ( sum r ) )
        }
        F → {}
    }
    ( add w 5 )
    ^ - ( sum w ) 21
}
