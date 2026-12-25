// closure_literal_after_an_arms_defer_drops_a_value_given_away_runs_clean: a `;` in an arm, a String of the arm handed to a `sink`, and a closure literal further down the function.
// Closed: the drop flags of what a defer keeps (`__dsnap_live__`) are put back when a closure's body has been compiled, as the other lists are (gen_closure_expr). AGORA-1800.
// main fcc628d8: accepted; the cleanup released the String a second time (heap-use-after-free).
// map: §7.1 | A2 | runs-clean | - | AGORA-1800: a closure literal made the cleanup forget that a kept value had been given away
$ `stdlib/core/string.nu`

@ text s t → String { ^ ( string_from ( nurl_str_cat t ` text of its own, on the heap` ) ) }

@ eat sink String x → v { ( nurl_println ( string_data x ) ) }

@ f i k → v { ? > k 0 { : String a ( text `a` ) ; { ( nurl_println `d` ) } ( eat a ) } {} : ( @ v ) c \ → v { ( nurl_println_int k ) } ( c ) }

@ main → i { ( f 1 ) ^ 0 }
