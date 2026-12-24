// what_a_call_lends_of_a_joined_argument_assigned_outward_runs_clean: `: String
// t ( same ? d a b )  = y t`, a and b bound in an inner block: what the call
// hands back was not known to be theirs, and `y` read it after their end (beside
// AGORA-1641).
// map: §2.2, §7.6 | A2 | runs-clean | - | a call lent a join's value lends what the arms name, or read a field of
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ same String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ g b c b d → String {
    : ~ String y ( txt )
    ? c {
        : String a ( txt )
        : W w ( mkw )
        : String t ( same ? d a . w s )
        = y t
    } {}
    ^ y
}

@ f b c → i { ^ + ( string_len ( g T c ) ) ( string_len ( g F c ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
