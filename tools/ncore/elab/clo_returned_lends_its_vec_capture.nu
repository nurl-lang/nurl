// clo_returned_lends_its_vec_capture: AGORA-1054. As
// clo_returned_lends_its_capture, over a `Vec` of numbers: the closure's
// code reads the length of the parameter it lends (`vec_len` of a view,
// `.slen`). The caller's Vec outlives every call.
$ `stdlib/core/vec.nu`

@ mk_len ( Vec i ) v → ( @ i ) { ^ \ → i { ^ ( vec_len [i] v ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( @ i ) f ( mk_len v )
    ^ + ( f ) ( f )
}
