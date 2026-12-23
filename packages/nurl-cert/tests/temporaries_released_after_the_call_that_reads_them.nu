// Results nobody binds, each released once by value after the call that
// reads it: a Vec, a slice read by its length and by an element, and one on
// a path of its own (AGORA-1608).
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

@ main → i {
    ^ - + + ( of_a_vec ) ( of_a_slice ) + ( of_an_element 1 ) ( on_one_path T ) 16
}
