// inout_struct_without_a_copy_given_a_sink_parameter_runs_clean: `@ set inout H z
// sink H x → v { = z x }`, H a struct with a `% Drop`: x's value goes over and z's old one is
// released, on the runs that store it.
// map: §7.6 | A2 | runs-clean | - | refused, in v0.105.0 too: "a borrowed 'H' would have to be copied here" (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ set inout H z sink H x → v { = z x }

@ on_some_runs b c inout H z sink H x → v { ? c { = z x } {} }

@ then_another inout H z sink H x → v {
    = z x
    = z ( mk 7 )
}

@ main → i {
    : ~ H a ( mk 1 )
    ( set a ( mk 2 ) )
    ( check == ( see a ) 2 `given over` )
    ( check == g_live 2 `the old value is gone` )
    ( on_some_runs F a ( mk 3 ) )
    ( check == ( see a ) 2 `not on this run` )
    ( check == g_live 2 `and the other one is gone` )
    ( on_some_runs T a ( mk 3 ) )
    ( check == ( see a ) 3 `on this run` )
    ( then_another a ( mk 4 ) )
    ( check == ( see a ) 7 `another after it` )
    ( check == g_live 7 `every other one is gone` )
    ^ 0
}
