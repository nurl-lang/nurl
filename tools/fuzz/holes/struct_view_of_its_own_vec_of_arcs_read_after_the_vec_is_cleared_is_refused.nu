// struct_view_of_its_own_vec_of_arcs_read_after_the_vec_is_cleared_is_refused: a struct holds a Vec of Arcs and a slice of the first Arc's payload; the Vec is cleared, then the slice is read
// The slice is a view of an element of the Vec field: vec_clear ends it (the Arc's last share goes and its block is freed).
// main 112b8ae: refused. Pins the field-precise rule A2's share-reach model must match (AGORA-1077).
// map: §2.10 | A2 | rejected | - | AGORA-1077: a stored view of an Arc payload the struct's own Vec held, read after the Vec is cleared
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: H { ( Vec ( Arc ( Vec i ) ) ) v ( Slice i ) s }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Vec ( Arc ( Vec i ) ) ) vs ( vec_new [( Arc ( Vec i ) )] )
    ( vec_push [( Arc ( Vec i ) )] vs ( arc_new [( Vec i )] buf ) )
    : ( Slice i ) p ( slice_from_vec [i] ( arc_get [( Vec i )] ( vec_at [( Arc ( Vec i ) )] vs 0 ) ) )
    : ~ H h @ H { vs p }
    ( vec_clear [( Arc ( Vec i ) )] . h v )
    ^ - ( slice_at [i] . h s 0 ) 5
}
