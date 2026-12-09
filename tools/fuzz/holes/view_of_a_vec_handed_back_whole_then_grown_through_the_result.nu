// view_of_a_vec_handed_back_whole_then_grown_through_the_result: a slice of a Vec, the Vec handed back whole by a `sink` callee in its result, grown through the result, then the slice read
// The view follows the Vec into the result's field; growing the field may move its buffer and ends it.
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view that followed its Vec through a sink callee ends when the Vec is grown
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
    : ~ W w ( wrap buf )
    ( vec_push [i] . w v 7 )
    ^ - ( slice_at [i] p 0 ) 5
}
