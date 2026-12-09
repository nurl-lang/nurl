// vec_element_viewing_a_sibling_buffer_after_the_sibling_is_removed_is_refused: element 1's slice views element 0's own Vec buffer (read through `vec_at`), element 0 is removed, then element 1's slice is read
// Closed: AGORA-1156, as the Rc payload form: no share is needed, a buffer an element owns goes with it.
// --walk-decides closed by AGORA-1157: a view reached through the holder's own elements is held as a dependency (`vdi_`), so a drop of some elements ends the holder.
// main 2b3d8ed47: accepted in both modes (valgrind: Invalid read of size 1).
// map: §2.10 | A2 | rejected | - | AGORA-1156: a sibling element's buffer released by vec_remove, viewed by the element left
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: E { ( Vec u ) v ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    : ( Vec u ) va ( vec_new [u] )
    ( vec_push [u] va 7 )
    : ( Vec u ) vb ( vec_new [u] )
    ( vec_push [u] vb 8 )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es @ E { va ( slice_from_vec [u] z ) } )
    : ( Slice u ) w ( slice_from_vec [u] . ( vec_at [E] es 0 ) v )
    ( vec_push [E] es @ E { vb w } )
    ( vec_remove [E] es 0 )
    : ( Slice u ) s1 . ( vec_at [E] es 0 ) s
    ( nurl_println_int # i ( slice_byte s1 0 ) )
    ^ 0
}
