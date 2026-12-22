// option_field_handed_to_a_sink_runs_clean: AGORA-1446: an option field of a struct handed to a `sink`, whole or by a match's payload
// The callee released the payload and so did the struct: a double free. The field is empty in the struct now, as a String field is.
// map: §2.1 | A2 | runs-clean | - | AGORA-1446: an option field moved out was still dropped by its struct
$ `stdlib/core/string.nu`

: Q { ? String o i n }

@ mk → Q { ^ @ Q { @ ?String { T ( string_from `a payload long enough for the heap` ) } 1 } }

@ eat sink String x → i { ^ ( string_len x ) }

@ eato sink ? String o → i { ^ ?? o { T x → ( string_len x ) F → 0 } }

@ whole → i { : Q r ( mk ) ^ ( eato . r o ) }

@ arm → i { : Q r ( mk ) ^ ?? . r o { T x → ( eat x ) F → 0 } }

@ main → i {
    ( nurl_println_int ( whole ) )
    ( nurl_println_int ( arm ) )
    ^ 0
}
