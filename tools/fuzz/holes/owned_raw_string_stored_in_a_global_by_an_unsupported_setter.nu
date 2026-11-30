// owned_raw_string_stored_in_a_global_by_an_unsupported_setter: a setter gives an `s` global its raw-text parameter; its caller hands it a raw string it owns, released at its scope's end, and the global is read after.
// The certificate's hole, not nurlc's: nurlc refuses it ("the global 'g_err' is given a view of 'msg'"). The setter is outside the translation (a store into a global), so certify gave it a stub whose signature only borrows the parameter, and accepted the program with M.safe and M.leak `assumed` on a stub the setter does not keep to. Closed (AGORA-1074): a function that gives a global anything but a number or a constant gets no stub, and the program is unsupported.
// map: §1 | A2 | rejected | - | an owned raw string kept in a global by a setter the translation does not cover, read after it is released
$ `stdlib/core/string.nu`

: ~ s g_err ``

@ set_err s msg → v { = g_err msg }

@ fail → v {
    : s m ( nurl_str_cat `a message built on the heap,` ` long enough` )
    ( set_err m )
}

@ main → i {
    ( fail )
    ( nurl_print g_err ) ( nurl_print `\n` )
    ^ 0
}
