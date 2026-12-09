// vec_element_viewing_a_sibling_rc_payload_after_the_sibling_is_removed_is_refused: element 1's slice views the payload of element 0's Rc (read through `vec_at`), element 0 is removed and its Rc's count reaches 0, then element 1's slice is read
// Closed: AGORA-1156, a view of a Vec's elements held by an element of the same Vec is marked; a drop of some elements keeps it held, ended, so the read is refused.
// --walk-decides closed by AGORA-1157: a view reached through the holder's own elements is held as a dependency (`vdi_`), so a drop of some elements ends the holder.
// main 2b3d8ed47: accepted (valgrind: Invalid read of size 1, prints the stale byte).
// map: §2.10 | A2 | rejected | - | AGORA-1156: a sibling element's Rc payload released by vec_remove, viewed by the element left
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: E { ( Rc ( Vec u ) ) r ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    : ( Vec u ) va ( vec_new [u] )
    ( vec_push [u] va 7 )
    : ( Vec u ) vb ( vec_new [u] )
    ( vec_push [u] vb 8 )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es @ E { ( rc_new [( Vec u )] va ) ( slice_from_vec [u] z ) } )
    : ( Slice u ) w ( slice_from_vec [u] ( rc_get [( Vec u )] . ( vec_at [E] es 0 ) r ) )
    ( vec_push [E] es @ E { ( rc_new [( Vec u )] vb ) w } )
    ( vec_remove [E] es 0 )
    : ( Slice u ) s1 . ( vec_at [E] es 0 ) s
    ( nurl_println_int # i ( slice_byte s1 0 ) )
    ^ 0
}
