// closure_that_gives_away_an_enum_a_call_lent_on_some_runs_refused: AGORA-2071 — `: ~ H b ( id a )  ? c { = b o } {}  : ( @ i ) g \ → i { ^ ( eat b ) }  ( g )`, an enum, which the closure has by value with its flag: on the runs without the `=` b is what `id` lent of `a`, and the program ended with a panic at the closure's first run. `( eat b )` without a closure was refused already.
// map: §7.5 | A2 | rejected | - | AGORA-2071: what a call lent of a parameter is no closure's to give away
$ `stdlib/core/string.nu`

: | H { Num i Txt String }

@ nm H h → i { ^ ?? h { Num k → k Txt t → ( nurl_str_to_int ( string_data t ) ) } }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int ( nm h ) ) } }

@ mk i n → H { ^ @ H { Num n } }

@ eat sink H x → i { ^ ( nm x ) }

@ id H x → H { ^ x }

@ f b c sink H a sink H o → i { : ~ H b ( id a ) ? c { = b o } {} : ( @ i ) g \ → i { ^ ( eat b ) } ^ ( g ) }

@ main → i { ( nurl_println_int ( f T ( mk 1 ) ( mk 2 ) ) ) ( nurl_println_int ( f F ( mk 3 ) ( mk 4 ) ) ) ^ 0 }
