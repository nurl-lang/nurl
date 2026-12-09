// struct_view_of_its_own_arc_read_after_the_arc_field_is_replaced_is_refused: a struct holds an Arc and a slice of the Arc's payload; the Arc field is given a new value, then the slice is read
// The slice is a view of an element of the Arc field: the new value ends it (the old block's count reaches zero and it is freed).
// main 112b8ae: refused. Pins the field-precise rule A2's share-reach model must match (AGORA-1077).
// map: §2.10 | A2 | rejected | - | AGORA-1077: a stored view of the struct's own Arc payload, read after the Arc field is replaced
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: H { ( Arc ( Vec i ) ) a ( Slice i ) s }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Arc ( Vec i ) ) a ( arc_new [( Vec i )] buf )
    : ( Slice i ) p ( slice_from_vec [i] ( arc_get [( Vec i )] a ) )
    : ~ H h @ H { a p }
    : ( Vec i ) b2 ( vec_new [i] )
    ( vec_push [i] b2 7 )
    = . h a ( arc_new [( Vec i )] b2 )
    ^ - ( slice_at [i] . h s 0 ) 5
}
