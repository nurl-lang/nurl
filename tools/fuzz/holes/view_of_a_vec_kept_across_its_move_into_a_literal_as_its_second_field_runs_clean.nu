// view_of_a_vec_kept_across_its_move_into_a_literal_as_its_second_field_runs_clean: a slice of a Vec, the Vec moved into a struct literal behind a number field, then the slice read
// Moving the Vec moves its handle, not its buffer: the slice is a view of the buffer where the Vec went, whichever field holds it (MEMORY.md §2.10). The second-field twin of view_of_a_vec_kept_across_its_move_into_a_literal_runs_clean.
// main 87f2efc, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1177: a live view of a Vec re-homed with the Vec into a literal's second field
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { i k ( Vec i ) v }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : W w @ W { 1 a }
    ^ - ( slice_at [i] s 0 ) 5
}
