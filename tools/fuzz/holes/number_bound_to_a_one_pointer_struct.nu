// number_bound_to_a_one_pointer_struct: `: Foo x 12345` for a `Foo { s ptr }`.
// Rejected: a number becomes no struct outside `unsafe`, whatever the struct holds (coerce_store_val). It was asked of the library's handles only. AGORA-1796.
// main fcc628d8: accepted; the number became the pointer: SEGV on the read.
// map: §7.1 | A1 | rejected | - | AGORA-1796: a number bound to a struct of one pointer became the address in it
: Foo { s ptr }

@ main → i {
    : Foo x 12345
    ( nurl_println . x ptr )
    ^ 0
}
