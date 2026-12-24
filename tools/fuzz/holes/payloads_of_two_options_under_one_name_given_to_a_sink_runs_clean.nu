// payloads_of_two_options_under_one_name_given_to_a_sink_runs_clean: the
// payloads of two matched options joined under one name, and that handed to a
// `sink`: neither option, or both, gave its value up (AGORA-1510).
// map: §2.2, §7.6 | A2 | runs-clean | - | the option whose payload the join selected goes, the other keeps its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ eat sink H h → i { ^ . h n }

@ f b c → i {
    : ?H o ( mko 1 )
    : ?H p ( mko 2 )
    ?? o { T x → { ?? p { T w → { : H z ? c w x ^ ( eat z ) } F → { ^ 0 } } } F → { ^ 0 } }
}

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
