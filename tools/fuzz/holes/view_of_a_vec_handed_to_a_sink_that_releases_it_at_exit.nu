// view_of_a_vec_handed_to_a_sink_that_releases_it_at_exit: a slice of a Vec, the Vec handed to a `sink` callee that releases it untouched at its exit and returns a new value, then the slice read
// The callee frees the Vec: the slice ends at the call.
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view of a Vec ends when a sink callee releases the Vec
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i kind ( Vec i ) host }
: W { i tag ( Vec i ) v }

@ wrap sink ( Vec i ) v → W { ^ @ W { 1 v } }

@ wrapg sink ( Vec i ) v → W { ( vec_push [i] v 9 ) ^ @ W { 1 v } }

@ eat sink ( Vec i ) v → W { ^ @ W { 1 ( vec_new [i] ) } }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : W w ( eat buf )
    ^ - ( slice_at [i] p 0 ) 5
}
