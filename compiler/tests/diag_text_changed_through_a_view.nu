// diag_text_changed_through_a_view.nu — a text (`s`) is read-only to checked code,
// and so is a Slice of one: a literal lies in memory that cannot be written, and
// the program ended with a signal (AGORA-2111).
$ `stdlib/core/slice.nu`

@ main → i {
    ( slice_put [u] ( slice_of_str `hello` ) 0 # u 65 )
    ^ 0
}
