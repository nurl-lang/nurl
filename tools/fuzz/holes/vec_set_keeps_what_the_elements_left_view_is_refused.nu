// vec_set_keeps_what_the_elements_left_view_is_refused: two elements view the Vec 'z'; vec_set changes one of them, 'z' is freed, and an element left is read
// Closed: AGORA-1156, a drop of some elements (or a new value through `*`) no longer takes away what every element holds: the elements left still hold their views of 'z'.
// main 2b3d8ed47: accepted by default (valgrind: Invalid read of size 1); --walk-decides refused it.
// map: §2.10 | A2 | rejected | - | AGORA-1156: vec_set of one element, a view of another binding the elements left hold
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: E { i k ( Slice u ) s }

@ main → i {
    : ( Vec u ) z ( vec_new [u] )
    ( vec_push [u] z 7 )
    : ( Vec u ) y ( vec_new [u] )
    : ( Vec E ) es ( vec_new [E] )
    ( vec_push [E] es @ E { 1 ( slice_from_vec [u] z ) } )
    ( vec_push [E] es @ E { 2 ( slice_from_vec [u] z ) } )
    ( vec_set [E] es 0 @ E { 5 ( slice_from_vec [u] y ) } )
    ( vec_free [u] z )
    : ( Slice u ) s1 . ( vec_at [E] es 1 ) s
    ( nurl_println_int # i ( slice_byte s1 0 ) )
    ^ 0
}
