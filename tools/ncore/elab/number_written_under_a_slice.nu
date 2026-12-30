// AGORA-2105: a number written into a `Vec` of numbers while a slice over it is
// in use: in a loop that reads the slice on, and through a struct's field. The
// buffer stays where it is and nothing is released, so A2 ends no view
// (`Edit.numSet`, `MInv.sim`).
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Row { ( Vec i ) xs i n }

@ shift ( Vec i ) d i n → i {
    : ( Slice i ) s ( slice_from_vec [i] d )
    : ~ i k 0
    ~ < k n {
        ( vec_put [i] d k + ( slice_len [i] s ) k )
        = k + k 1
    }
    ^ ( slice_len [i] s )
}

@ field inout Row r → i {
    : ( Slice i ) s ( slice_from_vec [i] . r xs )
    ( vec_put [i] . r xs 0 7 )
    ^ ( slice_len [i] s )
}

@ main → i {
    : ( Vec i ) d ( vec_new [i] )
    ( vec_push [i] d 3 )
    ( vec_push [i] d 4 )
    ( nurl_println_int ( shift d 2 ) )
    : ~ Row r @ Row { d 2 }
    ( nurl_println_int ( field r ) )
    ^ 0
}
