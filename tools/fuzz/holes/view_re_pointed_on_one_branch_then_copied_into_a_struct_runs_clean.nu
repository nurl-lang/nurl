// view_re_pointed_on_one_branch_then_copied_into_a_struct_runs_clean: a slice of a Vec re-pointed after the Vec's replacement on one branch, then copied into a struct field and read through it
// The copy takes the slice's value from either branch: a view of a live Vec on both. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a copy of a view alive on both paths of a join is alive
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice i ) v i n }

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 )
    : ~ ( Slice i ) s ( slice_from_vec [i] a )
    : ~ H h @ H { ( slice_from_vec [i] a ) 0 }
    : i c ( vec_len [i] a )
    ? == c 1 { = a ( vec_new [i] ) ( vec_push [i] a 1 ) = s ( slice_from_vec [i] a ) } {}
    = . h v s
    ^ - ( slice_at [i] . h v 0 ) 1
}
