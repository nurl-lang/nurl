// enum_literal_that_names_no_variant_is_refused: zero bytes were the first variant, with a String nobody made.
// map: §6.2 | A2 | rejected | - | AGORA-1566
$ `stdlib/core/string.nu`

: | E { A String B i }

@ main → i {
    : E e @ E {}
    ?? e { A t → { ( nurl_println ( string_data t ) ) } B k → { ( nurl_println_int k ) } }
    ^ 0
}
