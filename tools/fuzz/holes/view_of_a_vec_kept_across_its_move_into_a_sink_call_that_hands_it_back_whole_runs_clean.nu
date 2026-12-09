// view_of_a_vec_kept_across_its_move_into_a_sink_call_that_hands_it_back_whole_runs_clean: a slice of a Vec, the Vec handed to a `sink` function that returns it whole in a struct literal, then the slice read
// The callee moves the Vec's handle, not its buffer, into its result: the slice is a view of the buffer where the result went (MEMORY.md §2.10, AGORA-869: a program's function by its summary's SM_RMOVES). A2 types the call by `StmtT.letcallk` (AGORA-1174).
// nurlc at 46ba3be, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: a live view of a Vec kept across a sink call that hands the Vec back whole
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i n }

@ wrap sink ( Vec i ) v → W {
    ^ @ W { v 1 }
}

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : W w ( wrap a )
    ^ - ( slice_at [i] s 0 ) 5
}
