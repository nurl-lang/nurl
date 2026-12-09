// slice_of_a_vec_element_kept_across_its_remove_runs_clean: a slice of an element of a Vec of Vecs, the element removed and kept, then the slice read
// As for vec_pop: the removed element's buffer goes on in the result. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view into a removed element's buffer follows it into the result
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
    ^ - ( slice_at [i] s 0 ) 5
}
