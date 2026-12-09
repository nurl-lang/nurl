// view_of_a_vec_of_destructor_values_kept_across_its_move_into_a_literal_runs_clean: a slice of a Vec whose elements have a destructor, the Vec moved into a struct literal, then the slice read
// The literal holds destructor values, so it is bound under its glue (`letd`, AGORA-1174): the kept view follows the Vec into the struct, whose glue drops the elements where its scope ends, after the read.
// branch 423b518, the default build: accepted.
// map: §2.10 | A2 | runs-clean | - | AGORA-1174: a live view re-homed with an owner of destructor values into a glue-bound literal
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: D { i n }

% Drop D { @ drop D c → v {
        ( nurl_println `drop` )
    } }

: W { ( Vec D ) v i k }

@ main → i {
    : ( Vec D ) a ( vec_new [D] )
    ( vec_push [D] a @ D { 5 } )
    : ( Slice D ) s ( slice_from_vec [D] a )
    : W w @ W { a 1 }
    ^ - . ( slice_at [D] s 0 ) n 5
}
