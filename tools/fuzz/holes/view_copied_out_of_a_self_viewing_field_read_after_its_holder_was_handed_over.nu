// view_copied_out_of_a_self_viewing_field_read_after_its_holder_was_handed_over: a struct's slice field views its own Vec field; the slice is copied out, the struct handed to a callee that takes it over, and the copy read
// The callee releases the struct and the Vec's buffer with it: the copy points into freed memory. A move ends every view of the moved value (§2.1), the views copied out of its own self-viewing fields as much as any. The ownership engine let the value that went on take its views of its own parts with it by taking those loans off the ended set: the same loans the copy held, which so lived on after the move (AGORA-869). The value that goes on now holds loans of its own, made at the move.
// main c37ef6a, the default build: accepted, and the copy reads the next allocation's data; --walk-decides: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a view copied out of a self-viewing field, read after its holder was handed over
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Pair { ( Slice i ) s ( Vec i ) v }

@ give_up sink Pair p → v {}

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ~ Pair h @ Pair { ( slice_empty [i] ) a }
    = . h s ( slice_from_vec [i] . h v )
    : ( Slice i ) s . h s
    ( give_up h )
    : ( Vec i ) z ( vec_new [i] )
    ( vec_push [i] z 4242 )
    ^ - ( slice_at [i] s 0 ) * 0 ( vec_len [i] z )
}
