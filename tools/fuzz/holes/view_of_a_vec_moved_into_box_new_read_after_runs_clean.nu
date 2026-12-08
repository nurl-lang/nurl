// view_of_a_vec_moved_into_box_new_read_after_runs_clean: a slice of a Vec, the Vec moved into box_new, then the slice read
// box_new holds its argument whole in the block it makes (its declared summary, `* 0 - held`): the Vec's buffer is where it was, and the slice is a view of the box's value from there on (AGORA-869). B proves the raw code keeps it (B.boxNew_keeps); A2 types the call as a kept call (A2.HeldKeep.main_typed).
// map: §2.10 | A2 | runs-clean | - | AGORA-1181: a view of a Vec follows it into box_new's block
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/box.nu`

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : ( Box ( Vec i ) ) b ( box_new [( Vec i )] a )
    ^ - ( slice_at [i] s 0 ) 5
}
