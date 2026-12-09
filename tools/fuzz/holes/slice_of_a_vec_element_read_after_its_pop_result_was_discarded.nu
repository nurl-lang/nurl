// slice_of_a_vec_element_read_after_its_pop_result_was_discarded: a slice of the last element of a Vec of Vecs, the element popped and the result not kept, then the slice read
// A result not kept is released at once, the popped Vec's buffer with it. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view into a popped element ends with a discarded result
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ( Vec ( Vec i ) ) vv ( vec_new [( Vec i )] )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    ( vec_push [( Vec i )] vv a )
    : i n ( vec_len [( Vec i )] vv )
    : ( Slice i ) s ( slice_from_vec [i] ( vec_at [( Vec i )] vv - n 1 ) )
    ( vec_pop [( Vec i )] vv )
    ^ - ( slice_at [i] s 0 ) 5
}
