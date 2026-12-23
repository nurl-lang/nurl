// enum_literal_that_names_no_variant_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | `@ E { }`: the first variant, holding a String nobody made
$ `stdlib/core/string.nu`

: | E { A String B i }

@ main → i {
    : E e @ E {}
    ^ ?? e { A s → ( string_len s ) B i → i }
}
