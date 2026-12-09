// slice_of_a_vec_element_kept_across_its_pop_runs_clean: a slice of the last element of a Vec of Vecs, the element popped and kept, then the slice read
// The pop moves the element's handle into the result, not its buffer: the slice views the buffer, which the result holds now (MEMORY.md §2.10). The view is held as two, one of the container's elements and one of the result's payload: ending either ends it. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view into a popped element's buffer follows it into the result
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
    ^ - ( slice_at [i] s 0 ) 5
}
