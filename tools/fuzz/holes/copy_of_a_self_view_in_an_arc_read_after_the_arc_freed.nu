// copy_of_a_self_view_in_an_arc_read_after_the_arc_freed: a struct whose slice field views its Vec field, the slice copied out, the struct moved into an Arc, the Arc freed, then the copy read
// The copy follows the struct into the payload (arc_new holds it whole); freeing the Arc ends it.
// main 87f2efc, the default build: refused.
// map: §2.10 | A2 | rejected | - | AGORA-869: a copied-out self-view that followed its struct into an Arc ends when the Arc is freed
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
    : ( Slice i ) c . t s
    : ( Arc Two ) a ( arc_new [Two] t )
    ( arc_free [Two] a )
    ^ - ( slice_at [i] c 0 ) 5
}
