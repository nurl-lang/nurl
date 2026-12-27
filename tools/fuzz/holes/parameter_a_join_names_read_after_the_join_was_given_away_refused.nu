// parameter_a_join_names_read_after_the_join_was_given_away_refused: `: H z ? c a ( mk 2 )  ( eat z )  ( us a )`, `a` a parameter with a `% Drop` and no copy.
// Closed: where the join was `a`, `eat` released it, and `a` was read after. A `sink` parameter was refused there, any other was not.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a parameter that a join names goes with the join: it is moved on those runs
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ eat sink H x → i { ^ . x n }

@ f b c H a → i {
    : H z ? c a ( mk 2 )
    : i r ( eat z )
    ^ + r ( us a )
}

@ main → i { ( nurl_println_int ( f T ( mk 1 ) ) ) ^ 0 }
