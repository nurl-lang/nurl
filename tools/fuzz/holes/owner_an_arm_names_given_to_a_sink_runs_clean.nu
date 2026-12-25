// owner_an_arm_names_given_to_a_sink_runs_clean: an owner an arm names handed to
// a `sink` goes there on that path, as `( eat a )` would; it was refused
// (AGORA-1518).
// map: §2.2 | A2 | runs-clean | - | …and to a `sink`: right, and was refused
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ eat sink H h → i { ^ . h n }

@ f b c → i { : H a ( mkh 1 ) ^ ( eat ? c a ( mkh 2 ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
