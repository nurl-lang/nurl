// changeable_name_of_a_sink_options_payload_read_by_its_number_given_another_on_some_runs_refused: AGORA-2113 — the same of a `sink` option, pushed into a Vec: accepted by v0.107.1 too, and the destructor ran twice.
// map: §7.6 | A2 | rejected | - | AGORA-2113: a payload that an option keeps, or is given back with, has one owner
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: X { i n }
: ~ i g_d 0

% Drop X { @ drop X x → v { = g_d + g_d . x n } }

@ mk i n → X { ^ @ X { n } }

@ eat sink X x → i { ^ . x n }

@ non → ?X { ^ @ ?X { F } }

@ som i n → ?X { ^ @ ?X { T ( mk n ) } }

: W { X x }

@ run b c ( Vec X ) v sink ? X o → i { : ~ X b . o 1 ? c { = b ( mk 7 ) } {} ( nurl_print `.` ) ^ { ( vec_push [X] v b ) 0 } }

@ one b c → v { : ( Vec X ) v ( vec_new [X] ) : ~ ? X o ( som 100 ) ( nurl_println_int ( run c v o ) ) }

@ main → i { ( one T ) ( nurl_println_int g_d ) = g_d 0 ( one F ) ( nurl_println_int g_d ) ^ 0 }
