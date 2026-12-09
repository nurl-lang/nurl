// slice_of_a_vec_element_read_after_the_popped_value_was_grown: a slice of the last element of a Vec of Vecs, the element popped, grown through the result's payload, then the slice read
// Growing the popped Vec may move its buffer: the slice reads freed memory. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view into a popped element ends when the result's payload is grown
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ( Vec ( Vec i ) ) vv ( vec_new [( Vec i )] )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    ( vec_push [( Vec i )] vv a )
    : i n ( vec_len [( Vec i )] vv )
    : ( Slice i ) s ( slice_from_vec [i] ( vec_at [( Vec i )] vv - n 1 ) )
    : ?( Vec i ) p ( vec_pop [( Vec i )] vv )
    ?? p { T x → { ( vec_push [i] x 6 ) ( vec_push [i] x 7 ) ( vec_push [i] x 8 ) } F → {} }
    ^ - ( slice_at [i] s 0 ) 5
}
