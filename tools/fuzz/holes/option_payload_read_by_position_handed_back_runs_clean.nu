// option_payload_read_by_position_handed_back_runs_clean: AGORA-1446: the payload of an owned option read by position, `^ . r 1`
// The option released the payload on the way out and the caller got it all the same: a read after free, then a second free. It leaves the option now.
// map: §2.1 | A2 | runs-clean | - | AGORA-1446: a payload read by position was handed out and still dropped
$ `stdlib/core/string.nu`

@ mk i n → ?String { ^ @ ?String { T ( string_from `a payload long enough for the heap` ) } }

@ take → String { : ?String r ( mk 1 ) ^ . r 1 }

@ assigned → String {
    : ?String r ( mk 1 )
    : ~ String out ( string_from `another text that is on the heap` )
    = out . r 1
    ^ out
}

@ main → i {
    : String a ( take )
    : String b ( assigned )
    ( nurl_println ( string_data a ) )
    ( nurl_println ( string_data b ) )
    ^ 0
}
