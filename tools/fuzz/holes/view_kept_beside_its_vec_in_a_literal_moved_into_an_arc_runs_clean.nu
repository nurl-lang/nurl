// view_kept_beside_its_vec_in_a_literal_moved_into_an_arc_runs_clean: a slice of a Vec stored with the Vec in a struct literal, the struct moved into arc_new, then the slice kept outside read
// The literal's field and the binding hold the same view of the Vec; the struct goes whole into the payload, and so does the view, for both holders.
// main 87f2efc, the default build: refused (the slice ended at the move into arc_new).
// map: §2.10 | A2 | runs-clean | - | AGORA-869: a view of a Vec kept outside follows its struct into an Arc
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/arc.nu`

: Two { ( Slice i ) s ( Vec i ) v }

@ idt sink Two t → Two { ^ t }

@ main → i {
    : ( Vec i ) buf ( vec_new [i] )
    ( vec_push [i] buf 5 )
    : ( Slice i ) p ( slice_from_vec [i] buf )
    : Two t @ Two { p buf }
    : ( Arc Two ) a ( arc_new [Two] t )
    ^ - ( slice_at [i] p 0 ) 5
}
