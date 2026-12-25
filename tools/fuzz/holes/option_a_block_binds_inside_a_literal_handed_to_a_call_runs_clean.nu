// option_a_block_binds_inside_a_literal_handed_to_a_call_runs_clean: a literal
// bound in a block that stands in a literal handed to a call: its payload was
// taken for one the call's literal made, and released after the call as well as
// by the binding (beside AGORA-1518).
// map: §1 | A2 | runs-clean | - | what a block in an argument's literal makes is the block's
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

: O { ? H f i n }

@ peek O o → i { ^ . o n }

@ f b c → i { : ?H a @ ?H { T ( mkh 1 ) } ^ ( peek @ O { { : ?H l @ ?H { T ( mkh 5 ) } ? c l a } 7 } ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
