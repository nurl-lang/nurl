// slice_of_a_vec_element_read_after_the_removed_value_was_replaced: a slice of an element of a Vec of Vecs, the element removed, the result given a new value, then the slice read
// Replacing the result releases the removed Vec and its buffer. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view into a removed element ends with the result's old value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ( Vec ( Vec i ) ) vv ( vec_new [( Vec i )] )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    ( vec_push [( Vec i )] vv a )
    : i n ( vec_len [( Vec i )] vv )
    : ( Slice i ) s ( slice_from_vec [i] ( vec_at [( Vec i )] vv - n 1 ) )
    : ~ ? ( Vec i ) p ( vec_remove [( Vec i )] vv 0 )
    = p @ ?( Vec i ) { F }
    ^ - ( slice_at [i] s 0 ) 5
}
