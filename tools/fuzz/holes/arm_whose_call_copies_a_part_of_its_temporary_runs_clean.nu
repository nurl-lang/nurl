// arm_whose_call_copies_a_part_of_its_temporary_runs_clean: `? c ( pick d ( mk ) a ) ( mk )`, bound, handed back and handed on: the arm owns what its call copied
// main ec5b67431: the copy leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1837: an arm whose call hands back a copy
$ `stdlib/core/string.nu`

: B { String s i k }

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( mk ) 3 } }

@ pick b c String x String y → String { ? c { ^ x } {} ^ y }

@ id String x → String { ^ x }

@ f b c b d → String { : String a ( mk ) : String x ? c ( pick d ( mk ) a ) ( mk ) ^ x }

@ g b c b d → String { : String a ( mk ) ^ ? c ( pick d ( mk ) a ) ( mk ) }

@ h b c b d → i { : String a ( mk ) ^ ( string_len ? c ( pick d ( mk ) a ) ( mk ) ) }

@ all b c b d → i { ^ + + ( string_len ( f c d ) ) ( string_len ( g c d ) ) ( h c d ) }

@ main → i { ( nurl_println_int + + ( all T T ) ( all T F ) ( all F T ) ) ^ 0 }
