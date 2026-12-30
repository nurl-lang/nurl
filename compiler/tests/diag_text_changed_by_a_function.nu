// diag_text_changed_by_a_function.nu — see diag_text_changed_through_a_view.nu:
// the Slice comes from one function and is changed by another, which is read
// later (AGORA-2111).
$ `stdlib/core/slice.nu`

@ greeting → ( Slice u ) { ^ ( slice_window [u] ( slice_of_str `hello` ) 1 3 ) }

@ main → i {
    : ( Slice u ) v ( greeting )
    ( capital v )
    ^ 0
}

@ capital ( Slice u ) v → v { ( slice_put [u] v 0 # u 65 ) }
