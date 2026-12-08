// vec_element_viewing_a_later_pushed_sibling_buffer_after_that_sibling_is_removed_is_refused: element 0's slice views x's buffer before x is pushed, x is pushed as element 1 and removed, then element 0's slice is read
// The view was made on an earlier row than the move of x into the Vec, so it is a sibling's, not the moved value's own. The ownership engine refuses it. --walk-decides still accepts it (valgrind: Invalid read of size 1): it tracks x, whose type holds a view, as a borrow, so the move of x into the Vec is not seen (see view_of_a_field_of_a_view_holding_struct_pushed_then_removed_is_refused).
// map: §2.10 | A2 | rejected | - | AGORA-1157: a sibling element's buffer released by vec_remove, viewed by an element pushed before it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: E { ( Vec u ) v ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    : ( Vec u ) xa ( vec_new [u] )
    ( vec_push [u] xa 7 )
    : E x @ E { xa ( slice_from_vec [u] z ) }
    : ( Vec u ) va ( vec_new [u] )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es @ E { va ( slice_from_vec [u] . x v ) } )
    ( vec_push [E] es x )
    ( vec_remove [E] es 1 )
    : ( Slice u ) s0 . ( vec_at [E] es 0 ) s
    ( nurl_println_int # i ( slice_byte s0 0 ) )
    ^ 0
}
