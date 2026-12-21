// diag_pointer_minus_pointer.nu — '-' on two pointers. There is no
// operator-level pointer arithmetic: refused by nurlc, not handed to clang
// as `sub i64*`.
unsafe @ main → i {
    : *i p # *i ( nurl_alloc 16 )
    : *i q p
    : i d # i - q p
    ( nurl_free # s p )
    ^ d
}
