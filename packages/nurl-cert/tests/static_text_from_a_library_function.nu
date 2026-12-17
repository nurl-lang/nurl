$ `stdlib/core/string.nu`
$ `stdlib/core/errors.nu`

// AGORA-1270: a library function handing back static text (`→ s`, its
// summary `ret_unowned=1` with `rviews=:`: it views nothing it was handed)
// is taken in as a stub whose result is a view (`.slice .int`) lending
// nothing. The text is read after the error it was chosen by is gone,
// and a second message is held beside the first. (AGORA-1305: main also
// writes a number into a String, `string_push_float`, whose body crossed the
// raw boundary: a stub, so the term reads no library body, and both
// functions stay stubs; with only them called, their bodies are
// translated instead, library_body_translated.nu.)

@ show ParseErr e → i { ^ ( nurl_str_len ( parse_err_msg e ) ) }

@ both → i {
    : s a ( parse_err_msg @ ParseErr { Overflow } )
    : s b ( io_err_msg @ IoErr { NotFound } )
    ^ + ( nurl_str_len a ) ( nurl_str_len b )
}

@ main → i {
    : ~ String w ( string_from `w` )
    ( string_push_float w 7.5 )
    ^ + + ( show @ ParseErr { Empty } ) ( both ) ( string_len w )
}
