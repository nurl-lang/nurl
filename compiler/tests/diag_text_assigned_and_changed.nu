// diag_text_assigned_and_changed.nu — see diag_text_changed_through_a_view.nu: the
// text is what a String holds, and the Slice is assigned (AGORA-2111).
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : String name ( string_from `hello` )
    : ~ ( Slice u ) v ( slice_empty [u] )
    = v ( slice_of_str ( string_data name ) )
    ( slice_put [u] v 0 # u 65 )
    ^ 0
}
