// join_of_a_payload_read_by_its_number_and_a_fresh_value_runs_clean: `: H z ? c . q 1 ( mk 2 )`, H with a destructor and no copy, read and let go.
// Guard for AGORA-1897: the rule for a block that ends in such a payload took the arm for one too, and refused the binding, which lends the payload on the runs that arm is taken.
// map: §7.6 | A2 | runs-clean | - | an arm lends a payload read by its number: the join's flag tells who owns the value
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ f b c → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : H z ? c . q 1 ( mk 2 )
    ^ . z n
}

@ main → i {
    ( nurl_println_int ( f T ) )
    ( nurl_println_int ( f F ) )
    ^ 0
}
