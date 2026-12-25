// what_a_call_on_an_arm_lends_of_an_inner_local_assigned_outward_runs_clean: `=
// m ? d ( same a ) a`, `a` bound in an inner block: on the runs the call lent
// `a`, `m` held what the block's end released (AGORA-1547).
// map: §2.2, §7.6 | A2 | runs-clean | - | an arm that is a call lending a local of the arm's scope: copied where that ends first
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ same String x → String { ^ x }

@ eat sink String x → i { ^ ( string_len x ) }

@ g b c b d → String {
    : ~ String m ( txt )
    ? c {
        : String a ( txt )
        = m ? d ( same a ) a
    } {}
    ^ m
}

@ f b c → i { ^ + ( string_len ( g T c ) ) ( string_len ( g F c ) ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
