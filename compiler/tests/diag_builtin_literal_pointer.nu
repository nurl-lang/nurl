// diag_builtin_literal_pointer.nu — an integer literal where the
// parameter is a pointer. A literal is not an address: `( nurl_print 5 )`
// compiled clean and the program segfaulted dereferencing 5. Zero is the
// one literal that means something in a pointer position — the null
// pointer — and it is still accepted. A number held in a binding is
// refused too in safe code (diag_number_pointer_argument.nu); only an
// `unsafe` function may turn a number into a pointer.

@ main → i {
    ( nurl_print 5 )
    ^ 0
}
