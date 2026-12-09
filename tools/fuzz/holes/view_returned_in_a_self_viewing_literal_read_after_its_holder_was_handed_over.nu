// view_returned_in_a_self_viewing_literal_read_after_its_holder_was_handed_over: a function hands back a literal of a Vec and a slice of it; the caller copies the slice out through a getter, hands the struct to a callee that takes it over, and reads the copy
// The callee releases the Vec's buffer: the copy points into freed memory. The literal's slice views its own Vec field from the return on (a self-view the summary carries), and the getter's copy holds that view of the caller's binding - which the move to the callee ends (AGORA-869, as view_copied_out_of_a_self_viewing_field_read_after_its_holder_was_handed_over).
// main c37ef6a, the default build: accepted, and the copy reads the next allocation's data; --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view out of a returned self-viewing literal, read after its holder was handed over
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Pair { ( Slice i ) s ( Vec i ) v }

@ make_pair → Pair {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    ^ @ Pair { s a }
}

@ view_of Pair p → ( Slice i ) { ^ . p s }

@ give_up sink Pair p → v {}

@ main → i {
    : Pair h ( make_pair )
    : ( Slice i ) s ( view_of h )
    ( give_up h )
    : ( Vec i ) z ( vec_new [i] )
    ( vec_push [i] z 4242 )
    ^ - ( slice_at [i] s 0 ) * 0 ( vec_len [i] z )
}
