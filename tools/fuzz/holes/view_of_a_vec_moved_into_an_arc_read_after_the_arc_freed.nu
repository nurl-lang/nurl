// view_of_a_vec_moved_into_an_arc_read_after_the_arc_freed: a slice of a Vec, the Vec moved into an Arc's payload, the Arc freed, then the slice read
// The view followed the Vec into the payload; freeing the Arc releases the payload and ends it.
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view that followed its Vec into an Arc ends when the Arc is freed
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
    : ( Arc Impl ) a ( arc_new [Impl] @ Impl { 3 buf } )
    ( arc_free [Impl] a )
    ^ - ( slice_at [i] p 0 ) 5
}
