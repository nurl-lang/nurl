// join_of_a_payload_read_by_its_number_then_its_option_replaced_refused: `: String z ? c . q 1 ( sm )`, then `q` is given another value, and `z` is read.
// Guard for AGORA-1914: the binding was taken for one that is handed the old value, as one that a `??` arm's payload was given to is; nothing was, and it was read after its release.
// map: §5 | A2 | rejected | - | what reads a payload by its number is handed no old value, unless codegen links it: its borrow ends where the option is replaced
$ `stdlib/core/string.nu`

@ sm → String { ^ ( string_from `a text long enough for the heap` ) }

@ f b c → i {
    : ~ ? String q @ ?String { T ( sm ) }
    : String z ? c . q 1 ( sm )
    = q @ ?String { F }
    ^ ( string_len z )
}

@ main → i {
    ( nurl_println_int ( f T ) )
    ^ 0
}
