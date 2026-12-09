// struct_view_of_a_vec_replaced_on_one_branch_read_after: a struct holding a slice of a Vec, a separate slice re-pointed after the Vec's replacement on one branch, the struct's slice read after
// On that branch the struct's slice views the old Vec: freed. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a holder the same on both paths of a join keeps a view ended on one of them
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

    ^ - ( slice_at [i] . h v 0 ) 1
}
