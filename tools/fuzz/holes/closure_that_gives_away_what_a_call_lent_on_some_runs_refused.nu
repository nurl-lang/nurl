// closure_that_gives_away_what_a_call_lent_on_some_runs_refused: AGORA-2071 — `: ~ H b ( id a )  ? c { = b o } {}  : ( @ i ) g \ → i { ^ ( eat b ) }  ( g )`, a struct, which the closure has by pointer: on the runs without the `=` b is what `id` lent of `a`, and the program ended with a panic at the closure's first run. `( eat b )` without a closure was refused already.
// map: §7.5 | A2 | rejected | - | AGORA-2071: what a call lent of a parameter is no closure's to give away
$ `stdlib/core/string.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ eat sink H x → i { ^ . x n }

@ id H x → H { ^ x }

@ f b c sink H a sink H o → i { : ~ H b ( id a ) ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eat b ) } ^ ( g ) }

@ main → i { ( nurl_println_int ( f T ( mk 1 ) ( mk 2 ) ) ) ( nurl_println_int ( f F ( mk 3 ) ( mk 4 ) ) ) ^ 0 }
