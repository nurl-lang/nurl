// diag_lex_float_exponent_empty.nu — a float literal whose exponent has
// no digit ('1.0e', '1.0e+', '-2.5e-'). A lexer diagnostic at the
// literal, fail-fast like the other malformed literals; the IR clang
// would refuse is never written.
@ main → i {
    : f x 1.0e+
    ^ # i x
}
