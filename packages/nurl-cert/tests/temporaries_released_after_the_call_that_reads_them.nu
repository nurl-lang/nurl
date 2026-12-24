// Results nobody binds, each released once by value after the call that
// reads it: a Vec, a slice read by its length and by an element, one on a
// path of its own, and one made in each round of a loop, one
// that ends and one that only a panic ends (AGORA-1608).
$ `stdlib/core/vec.nu`

@ mk i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ v
}

@ up_to i n → [i { ^ [i | 1 2 n] }

@ count ( Vec i ) v i k → i { ^ + k ( vec_len [i] v ) }

@ span [i xs i k → i { ^ + k . xs length }

@ of_a_vec → i { ^ ( count ( mk 7 ) 3 ) }

@ of_a_slice → i { ^ ( span ( up_to 3 ) 3 ) }

@ of_an_element i k → i { ^ . ( up_to 3 ) k }

@ on_one_path b c → i {
    ? c { ^ ( count ( mk 7 ) 3 ) } {}
    ^ 4
}

@ in_a_loop i n → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k n {
        = s + s ( count ( mk k ) 1 )
        = k + k 1
    }
    ^ s
}

@ until_a_panic → i {
    : ~ i k 0
    ~ T {
        = k + k ( count ( mk k ) 1 )
        ? > k 100 { ( nurl_panic `enough` ) } {}
    }
    ^ k
}

@ main → i {
    ? == ( in_a_loop 1 ) 7 { ^ ( until_a_panic ) } {}
    ^ - + + + ( of_a_vec ) ( of_a_slice ) + ( of_an_element 1 ) ( on_one_path T ) ( in_a_loop 3 ) 22
}
