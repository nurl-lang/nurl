// view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_and_a_view_runs_clean: a slice of a Vec kept across the Vec's move into a literal of a struct with a destructor whose other field is a view of a second Vec, then the slice read
// The literal holds a view and runs a destructor, so its binding is armed (AGORA-1174): the kept view follows the Vec into the struct, and the second Vec outlives the struct, whose destructor reads its view where its scope ends.
// branch 118ccc9, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: a live view re-homed with its owner into an armed destructor-bound literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v ( Slice i ) t }

% Drop W { @ drop W c → v {
        ( nurl_println `drop` )
    } }

@ main → i {
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 7 )
    : ( Slice i ) t ( slice_from_vec [i] b )
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : W w @ W { a t }
    ^ - ( slice_at [i] s 0 ) 5
}
