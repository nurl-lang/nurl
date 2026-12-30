// diag_text_changed_out_of_a_join.nu — see diag_text_changed_through_a_view.nu: one
// arm is a buffer, the other a text (AGORA-2111).
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec u ) buf ( vec_zeroed [u] 4 )
    : ( Slice u ) v ? > ( vec_len [u] buf ) 9 ( slice_from_vec [u] buf ) ( slice_of_str `hello` )
    ( slice_put [u] v 0 # u 65 )
    ^ 0
}
