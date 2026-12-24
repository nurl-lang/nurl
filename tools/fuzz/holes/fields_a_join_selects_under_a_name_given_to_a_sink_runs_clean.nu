// fields_a_join_selects_under_a_name_given_to_a_sink_runs_clean: `: String k ? c
// . w s . u s  ( eat k )`: the callee released the field, and its struct
// released it again (AGORA-1547).
// map: §2.2, §7.6 | A2 | runs-clean | - | a name for one of two fields: the callee is given a copy, each struct keeps its field
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ same String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ f b c → i { : W w ( mkw ) : W u ( mkw ) : String k ? c . w s . u s ^ ( eat k ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
