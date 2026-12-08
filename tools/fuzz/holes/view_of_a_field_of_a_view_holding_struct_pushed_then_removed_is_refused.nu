// view_of_a_field_of_a_view_holding_struct_pushed_then_removed_is_refused: w views x's own Vec field, x (whose other field is a view) is pushed into a Vec and removed, then w is read
// The ownership engine refuses it (x moved at the push ends w).
// --walk-decides closed by AGORA-1183: x, an owner of storage whose type holds a view, is a borrow to the walk for its views, but the push now stores it (__bck_d_owner), so w's source goes to the Vec's element and the remove ends w.
// map: §2.10 | A2 | rejected | - | a view of a field of a struct that holds views, the struct moved into a container and released there
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: E { ( Vec u ) v ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    : ( Vec u ) xa ( vec_new [u] )
    ( vec_push [u] xa 7 )
    : E x @ E { xa ( slice_from_vec [u] z ) }
    : ( Slice u ) w ( slice_from_vec [u] . x v )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es x )
    ( vec_remove [E] es 0 )
    ( nurl_println_int # i ( slice_byte w 0 ) )
    ^ 0
}
