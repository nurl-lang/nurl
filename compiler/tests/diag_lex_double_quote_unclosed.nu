// diag_lex_double_quote_unclosed.nu — a double quote that no double quote
// closes on its line. Refused at the quote.
@ main → i {
    ( nurl_println "hello )
    ^ 0
}
