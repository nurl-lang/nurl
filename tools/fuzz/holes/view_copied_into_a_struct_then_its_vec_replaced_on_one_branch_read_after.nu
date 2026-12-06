// view_copied_into_a_struct_then_its_vec_replaced_on_one_branch_read_after: a slice copied into a struct field, then on one branch the Vec given a new value and the slice re-pointed; the struct's copy read after
// The struct's copy was taken before the replacement: on that branch it views freed memory. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a copy made before a view's end on one path is ended at the join
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice i ) v i n }

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 )
    : ~ ( Slice i ) s ( slice_from_vec [i] a )
    : ~ H h @ H { ( slice_from_vec [i] a ) 0 }
    : i c ( vec_len [i] a )
    ? == c 1 { = . h v s = a ( vec_new [i] ) ( vec_push [i] a 1 ) = s ( slice_from_vec [i] a ) } {}

    ^ - ( slice_at [i] . h v 0 ) 1
}
