// variant_over_a_parameter_given_to_a_call_that_hands_back_a_view_runs_clean: `( txt @ U { One p } )  . p n`, `txt` hands back a view of the text in it: `p` stays the parameter it was.
// Opened: it was refused, "'p' is used after it was moved", as if `txt` had handed the literal back.
// AGORA-1880. ASan: clean.
// map: §7.6 | A2 | runs-clean | - | a literal over a parameter takes it over only where the literal itself is handed back
$ `stdlib/core/string.nu`

: | U { One H None }

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ uso ? H x → i { ^ ?? x { T h → ( us h ) F → 0 } }

@ txt U u → s { ^ ?? u { One k → ( string_data . k t ) None → `` } }

@ f H p → i {
    ( nurl_println ( txt @ U { One p } ) )
    ^ . p n
}

@ main → i {
    ( nurl_println_int ( f ( mk 1 ) ) )
    ^ 0
}
