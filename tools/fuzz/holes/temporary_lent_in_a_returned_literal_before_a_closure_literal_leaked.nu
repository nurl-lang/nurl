// temporary_lent_in_a_returned_literal_before_a_closure_literal_leaked: `^ @ R { p \ → i { ^ 1 } }`: the `^` in the closure's body cleared what the literal around it had said it lends, and a temporary handed in as p was nobody's.
// map: §7.6 | A2 | runs-clean | - | AGORA-1494: what a closure's body returns says nothing of the function around it
$ `stdlib/core/string.nu`

: R { String a ( @ i ) f }

@ clo String p → R { ^ @ R { p \ → i { ^ 1 } } }

@ main → i {
    : R r ( clo ( string_from `a text long enough for a block of its own` ) )
    ( nurl_println_int ( string_len . r a ) )
    : String t ( string_from `a second one, read after the literal` )
    { : R q ( clo t ) ( nurl_println_int ( string_len . q a ) ) }
    ( nurl_println_int ( string_len t ) )
    ^ 0
}
