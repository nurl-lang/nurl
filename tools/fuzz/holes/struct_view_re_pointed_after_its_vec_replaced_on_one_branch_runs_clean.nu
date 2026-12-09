// struct_view_re_pointed_after_its_vec_replaced_on_one_branch_runs_clean: a struct holding a slice of a Vec; on one branch the Vec is given a new value and the struct a new slice of it; the struct's slice read after
// On either branch the struct's slice views a live Vec. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a held view ended on one branch only, the holder given a new value there, is alive at the join
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { ( Slice i ) v i n }

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 )
    : ~ ( Slice i ) s ( slice_from_vec [i] a )
    : ~ H h @ H { ( slice_from_vec [i] a ) 0 }
    : i c ( vec_len [i] a )
    ? == c 1 { = a ( vec_new [i] ) ( vec_push [i] a 1 ) = h @ H { ( slice_from_vec [i] a ) 1 } } {}

    ^ - ( slice_at [i] . h v 0 ) 1
}
