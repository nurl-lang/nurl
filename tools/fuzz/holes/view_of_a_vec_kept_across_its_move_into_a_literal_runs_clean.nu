// view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean: a slice of a Vec, the Vec moved into a struct literal, then the slice read
// Moving the Vec moves its handle, not its buffer: the slice is a view of the buffer where the Vec went (MEMORY.md §2.10, agora #337). The control for the probes of a view that had ended before the move (AGORA-869).
// main 87f2efc, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a live view of a Vec re-homed with the Vec into a literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i k }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : W w @ W { a 1 }
    ^ - ( slice_at [i] s 0 ) 5
}
