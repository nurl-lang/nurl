// binding_of_a_join_with_a_field_on_one_arm_given_away: `: String keep ? c . b ff ( mk )`
// given to a `sink`: on the path that lends the field, the callee is given a copy.
// map: §7.6 | A2 | runs-clean | - | AGORA-1460: the callee was given b's own field, and b released it again

$ `stdlib/core/string.nu`

: FF { String ff i n }

@ mk s x → String { ^ ( string_from x ) }

@ eat sink String a → v { ( nurl_println ( string_data a ) ) }

@ f1 b c → v { : FF b @ FF { ( mk `a long string on the heap` ) 1 } : String keep ? c . b ff ( mk `z long string on the heap` ) ( eat keep ) }

@ main → i { ( f1 T ) ( f1 F ) ^ 0 }
