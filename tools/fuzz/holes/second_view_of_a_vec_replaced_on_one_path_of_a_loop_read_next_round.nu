// second_view_of_a_vec_replaced_on_one_path_of_a_loop_read_next_round: two slices of a Vec; on one round the Vec is given a new value and only the first slice re-pointed; the second read the next round
// The second slice still views the old Vec on that path: freed. (AGORA-869)
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a binding the same on both paths of a join keeps a view ended on one of them
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ main → i {
    : ~ ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 1 )
    : ~ ( Slice i ) s ( slice_from_vec [i] a )
    : ~ ( Slice i ) w ( slice_from_vec [i] a )
    : ~ i k 0
    : ~ i t 0
    ~ < k 3 {
        = t + t ( slice_at [i] w 0 )
        ? == k 1 { = a ( vec_new [i] ) ( vec_push [i] a 2 ) = s ( slice_from_vec [i] a ) } {}
        = k + k 1
    }
    ^ - t 4
}
