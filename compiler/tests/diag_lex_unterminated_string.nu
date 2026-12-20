// diag_lex_unterminated_string.nu — a backtick string that no backtick
// closes before the end of the file. Reported at the opening backtick as
// an unterminated string, not at the end of the file as an operator
// short of an argument.
@ main → i {
    ( nurl_println `hello )
    ^ 0
}
