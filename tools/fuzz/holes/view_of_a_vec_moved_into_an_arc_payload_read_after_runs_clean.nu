// view_of_a_vec_moved_into_an_arc_payload_read_after_runs_clean: a slice of a Vec, the Vec moved into a struct literal handed to arc_new, then the slice read
// arc_new keeps its argument whole in the payload it makes, on its one way out: the Vec's buffer is where it was, and the slice is a view of the payload's field from there on (eng_call_mo, AGORA-869).
// main 87f2efc, the default build: refused (the slice ended at the move into the literal).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view of a Vec follows it into an arc_new payload
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Impl { i kind ( Vec i ) host }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : ( Arc Impl ) a ( arc_new [Impl] @ Impl { 3 buf } )
    ^ - ( slice_at [i] p 0 ) 5
}
