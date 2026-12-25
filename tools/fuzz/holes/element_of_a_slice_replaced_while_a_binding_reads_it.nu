// element_of_a_slice_replaced_while_a_binding_reads_it: `: String row . b z  = . b z ( string_from … )`: the slice releases the element row reads, so a read of row after it is refused
// main ec5b67431: accepted, heap-use-after-free.
// map: §7.6 | A1 | rejected | - | AGORA-1428: an element of an owned slice replaced while a binding of it lives
$ `stdlib/core/string.nu`

@ main → i {
    : i z 0
    : ~ [String b [String | ( string_from `a long string on the heap` )]
    : String row . b z
    = . b z ( string_from `n long string on the heap` )
    ( nurl_println ( string_data row ) )
    ^ 0
}
