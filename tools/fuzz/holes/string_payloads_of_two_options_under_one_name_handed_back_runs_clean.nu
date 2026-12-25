// string_payloads_of_two_options_under_one_name_handed_back_runs_clean: the
// String payloads of two options joined under one name and handed back: both
// options were told their value had left, and the one not selected leaked
// (AGORA-1510).
// map: §2.2, §7.6 | A2 | runs-clean | - | …of a type with a copy: the option not selected keeps its value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ mko i n → ?String { ^ @ ?String { T ( string_from `some text on the heap, long` ) } }

@ g b c → String {
    : ?String o ( mko 1 )
    : ?String p ( mko 2 )
    ?? o { T x → { ?? p { T w → { : String z ? c w x ^ z } F → {} } } F → {} }
    ^ ( string_new )
}

@ f b c → i { : String s ( g c ) ^ ( string_len s ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
