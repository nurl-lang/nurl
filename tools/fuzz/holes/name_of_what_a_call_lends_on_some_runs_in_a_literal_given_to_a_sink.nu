// name_of_what_a_call_lends_on_some_runs_in_a_literal_given_to_a_sink: a binding
// of a call that hands its argument back on some runs only, put into a literal
// that a `sink` takes: released with the literal and by its owner (beside
// AGORA-1518).
// map: §7.6 | A2 | rejected | - | …and in a literal a `sink` takes, where a call lends on some runs
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ either H h b c → H { ^ ? c h ( mkh 5 ) }

@ eat sink G g → i { ^ . g n }

@ f b c → i { : H a ( mkh 1 ) : H k ( either a c ) ^ ( eat @ G { k 1 } ) }

@ main → i { ( nurl_println_int + ( f > ( nurl_argc ) 0 ) ( f < ( nurl_argc ) 0 ) ) ^ 0 }
