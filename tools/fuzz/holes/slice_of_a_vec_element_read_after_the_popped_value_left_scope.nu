// slice_of_a_vec_element_read_after_the_popped_value_left_scope: a slice of the last element of a Vec of Vecs, the element popped into a binding of an inner block, then the slice read after the block
// The binding is released at the block's end with the popped Vec's buffer. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view into a popped element ends where the result is released
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ( Vec ( Vec i ) ) vv ( vec_new [( Vec i )] )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    ( vec_push [( Vec i )] vv a )
    : i n ( vec_len [( Vec i )] vv )
    : ( Slice i ) s ( slice_from_vec [i] ( vec_at [( Vec i )] vv - n 1 ) )
    { : ?( Vec i ) p ( vec_pop [( Vec i )] vv ) }
    ^ - ( slice_at [i] s 0 ) 5
}
