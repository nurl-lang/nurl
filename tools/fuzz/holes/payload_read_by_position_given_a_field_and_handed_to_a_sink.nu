// payload_read_by_position_given_a_field_and_handed_to_a_sink: AGORA-1496: `: ~ H x . o 1  = . x t new  ( eat x )`, H a `% Drop` type
// `x` took the new field on its own, the callee dropped the whole value, and x's scope dropped that field again. A part read under a name that can be assigned again is lent: it is not handed on.
// map: §7.6 | A2 | rejected | - | AGORA-1496: a payload read by position under a `: ~` name was handed on with a field `x` had been given
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ eat sink H h → i { ^ . h n }

@ main → i {
    : ?H o ( mk 1 )
    : ~ H x . o 1
    = . x t ( string_from `another text on the heap` )
    ( nurl_println_int ( eat x ) )
    ^ 0
}
