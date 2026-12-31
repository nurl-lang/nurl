// closure_that_hands_back_a_closure_over_a_closure_over_what_it_captured_runs_clean: AGORA-1989 — the same one closure deeper: `: ( @ i ) h ( lens c ) ^ \ → i { ^ ( h ) }`.
// map: §7.5 | A2 | runs-clean | - | AGORA-1989: the closure that a closure hands back owns what it captured
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ str i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ lens String q → ( @ i ) { ^ \ → i { ^ ( string_len q ) } }

@ idc ( @ i ) x → ( @ i ) { ^ x }

@ lent s t → ( @ i ) { ^ \ → i { ^ ( nurl_str_len t ) } }

: Q { String a i k }

@ two b c String x String y → ( @ i ) { ? c { ^ ( lens x ) } {} ^ ( lens y ) }

@ dup String x → String { ^ ( string_from ( string_data x ) ) }

: D { i n String t }

% Drop D { @ drop D d → v { ( nurl_print `d` ) } }

@ lend D q → ( @ i ) { ^ \ → i { ^ + . q n ( string_len . q t ) } }

: ~ i g_k 0

@ main → i { : ~ String c ( str 1 ) : ( @ ( @ i ) ) g \ → ( @ i ) { : ( @ i ) h ( lens c ) ^ \ → i { ^ ( h ) } } : ( @ i ) r ( g ) = c ( str 5 ) ( nurl_println_int ( r ) ) ^ 0 }
