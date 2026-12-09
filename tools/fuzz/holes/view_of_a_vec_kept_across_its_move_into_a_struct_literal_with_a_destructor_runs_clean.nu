// view_of_a_vec_kept_across_its_move_into_a_struct_literal_with_a_destructor_runs_clean: a slice of a Vec kept across the Vec's move into a literal of a struct with a destructor, then the slice read
// The literal is bound with its destructor (`letd`, AGORA-1174): the kept view follows the Vec into the struct, whose destructor runs where its scope ends, after the read.
// branch bce80e0, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: a live view re-homed with its owner into a destructor-bound literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: W { ( Vec i ) v i k }

% Drop W { @ drop W c → v {
        ( nurl_println `drop` )
    } }

@ main → i {
    : ( Vec i ) a ( vec_new [i] )
    ( vec_push [i] a 5 )
    : ( Slice i ) s ( slice_from_vec [i] a )
    : W w @ W { a 1 }
    ^ - ( slice_at [i] s 0 ) 5
}
