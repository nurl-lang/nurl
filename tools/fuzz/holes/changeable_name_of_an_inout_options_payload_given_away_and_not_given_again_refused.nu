// changeable_name_of_an_inout_options_payload_given_away_and_not_given_again_refused: AGORA-2113 — `?? o { T p → { : ~ X b p … ( eat b ) } … }`, `o` an `inout` parameter: the caller got its option back with a payload that `eat` had released. Accepted by v0.107.1 too.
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

@ run b c ( Vec X ) v inout ? X o → i { ^ ?? o { T p → { : ~ X b p ? c { = b ( mk 7 ) } {} ( nurl_print `.` ) ( eat b ) } F → 0 } }

@ one b c → v { : ( Vec X ) v ( vec_new [X] ) : ~ ? X o ( som 100 ) ( nurl_println_int ( run c v o ) ) }

@ main → i { ( one T ) ( nurl_println_int g_d ) = g_d 0 ( one F ) ( nurl_println_int g_d ) ^ 0 }
