// diag_foreign_keyword_let.nu — 'let' from another language. The
// diagnostic names NURL's binding, ': type name value'.
@ main → i {
    let x 1
    ^ 0
}
