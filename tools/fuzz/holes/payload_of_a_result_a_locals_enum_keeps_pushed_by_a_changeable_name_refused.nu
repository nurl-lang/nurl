// payload_of_a_result_a_locals_enum_keeps_pushed_by_a_changeable_name_refused: AGORA-2149 — the same of the error arm of a result in an enum this function owns.
// map: §7.6 | A2 | rejected | - | AGORA-2149: an enum keeps a payload with no copy, and what is in it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: X { i n }
: ~ i g_d 0

% Drop X { @ drop X x → v { = g_d + g_d . x n } }

: ~ i g_m 0

@ mk i n → X { = g_m + g_m n ^ @ X { n } }

@ eat sink X x → i { ^ . x n }

@ non → ?X { ^ @ ?X { F } }

@ som i n → ?X { ^ @ ?X { T ( mk n ) } }

: W { X x }

@ mw i n → W { ^ @ W { ( mk n ) } }

: | O1 { Has1 ? X No1 }
: | O2 { Has2 ?? X No2 }
: | R1 { HasR ! X i NoR }
: | R2 { HasF ! i X NoF }
: | OW { HasW ? W NoW }
: S1 { ? X f i k }
: | OS { HasS S1 NoS }

@ eatw sink W w → i { ^ . . w x n }

@ run b c ( Vec X ) v i n0 → v { : ~ R2 o @ R2 { HasF @ !i X { F ( mk 100 ) } } ?? o { HasF q → ?? q { F p → { : ~ X b p ( vec_push [X] v b ) } T e → {} } NoF → {} } }

@ report → v {
    ? != g_d g_m { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
    = g_d 0 = g_m 0
}

@ one b c → v { { : ( Vec X ) v ( vec_new [X] ) ( run c v 1 ) } ( report ) }

@ main → i { ( one T ) ( one F ) ^ 0 }
