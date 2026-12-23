// joined_options_with_no_copy_handed_to_a_sink: AGORA-1465: `( eat ? c a z )`, a and z options of a `% Drop` value
// The join only lends its arms' bindings; an option of a type with no copy went to the callee as it was, and its binding released it again. A plain value of that type was refused.
// map: §7.6 | A2 | rejected | - | AGORA-1465: a join's value with no copy, an option or a result, was not refused for a `sink`
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_println ( string_data . h t ) ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `some text on the heap` ) } } }

@ eat sink ? H o → i { ^ ?? o { T x → . x n F → 0 } }

@ f b c → i {
    : ?H a ( mk 1 )
    : ?H z ( mk 2 )
    ^ ( eat ? c a z )
}

@ main → i {
    ( nurl_println_int + ( f T ) ( f F ) )
    ^ 0
}
