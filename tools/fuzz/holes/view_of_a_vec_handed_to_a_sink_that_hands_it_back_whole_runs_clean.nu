// view_of_a_vec_handed_to_a_sink_that_hands_it_back_whole_runs_clean: a slice of a Vec, the Vec handed to a `sink` callee that hands it back whole as a field of its result, then the slice read
// On every return the callee holds the Vec untouched at one place in its result (SM_RMOVES, strict): the slice is a view of the result's field there.
// main 87f2efc, the default build: refused (the slice ended when the Vec was handed to the callee).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view of a Vec follows it through a sink callee that hands it back whole
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i kind ( Vec i ) host }
: W { i tag ( Vec i ) v }

@ wrap sink ( Vec i ) v → W { ^ @ W { 1 v } }

@ wrapg sink ( Vec i ) v → W { ( vec_push [i] v 9 ) ^ @ W { 1 v } }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : W w ( wrap buf )
    ^ - ( slice_at [i] p 0 ) 5
}
