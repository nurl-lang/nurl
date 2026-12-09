// view_of_a_vec_handed_to_a_sink_that_hands_it_back_on_one_path_only: a slice of a Vec, the Vec handed to a `sink` callee that hands it back on one path and releases it at its exit on the other, then the slice read
// On the path taken the callee releases the Vec: the slice would read freed memory. Only a callee that holds the Vec at one place on every return keeps the views others hold of it (SM_RMOVES strict); the exit case is good only for the value's own views.
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view of a Vec does not follow it into a callee that may release it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i kind ( Vec i ) host }
: W { i tag ( Vec i ) v }

@ wrap sink ( Vec i ) v → W { ^ @ W { 1 v } }

@ wrapg sink ( Vec i ) v → W { ( vec_push [i] v 9 ) ^ @ W { 1 v } }

@ pick sink ( Vec i ) v b c → W { ? c { ^ @ W { 1 v } } {} ^ @ W { 2 ( vec_new [i] ) } }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : W w ( pick buf F )
    ^ - ( slice_at [i] p 0 ) 5
}
