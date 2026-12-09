// view_re_pointed_after_its_vec_replaced_on_one_path_of_a_loop_runs_clean: a slice of a Vec read each round of a loop; on one round the Vec is given a new value and the slice re-pointed at it
// The slice is valid on both paths into the next round: on one it views the old Vec, untouched there, on the other the new one. The old view's end on one path is no fact about a binding given a new value after it. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view ended on one path only, re-pointed there, is alive at the join
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 )
    : ~ ( Slice i ) s ( slice_from_vec [i] a )
    : ~ i k 0
    : ~ i t 0
    ~ < k 3 {
        = t + t ( slice_at [i] s 0 )
        ? == k 1 { = a ( vec_new [i] ) ( vec_push [i] a 2 ) = s ( slice_from_vec [i] a ) } {}
        = k + k 1
    }
    ^ - t 4
}
