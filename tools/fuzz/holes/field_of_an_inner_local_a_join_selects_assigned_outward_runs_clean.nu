// field_of_an_inner_local_a_join_selects_assigned_outward_runs_clean: a name for
// a field of an inner block's local that a join selected, given to an outer
// binding: read after the local's end (AGORA-1547).
// map: §2.2, §7.6 | A2 | runs-clean | - | …and so is a field an arm reads, under a name
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ same String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ g b c b d → String {
    : ~ String y ( txt )
    ? c {
        : W w ( mkw )
        : W u ( mkw )
        : String t ? d . w s . u s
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
