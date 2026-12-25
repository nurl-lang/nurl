// (AGORA-1656) A slice of the Vec is read after the closure's call may have
// moved its buffer.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ add ( Vec i ) v i x → v { ( vec_push [i] v x ) }

@ twice ( @ i i ) f → i { ^ + ( f 1 ) ( f 2 ) }

@ main → i {
    : ( Vec i ) log ( vec_new [i] )
    ( vec_push [i] log 3 )
    : ( Slice i ) s ( slice_from_vec [i] log )
    : i r ( twice \ i x → i {
        ( add log x )
        ^ x
    } )
    ^ + r ( slice_at [i] s 0 )
}
