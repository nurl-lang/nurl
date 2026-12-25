// field_of_a_calls_result_a_block_ends_in_given_to_a_call_runs_clean: `(
// string_len { . ( mkw ) s } )` leaked the result, and `( eat { . ( mko ) o }
// )`, `o` an option, released its field twice (AGORA-1547).
// map: §7.5 | A2 | runs-clean | - | a block that ends in a field of a call's result is that read
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: W { String s i k }

: O { ? String o i k }

@ mkw → W { ^ @ W { ( txt ) 1 } }

@ mko → O { ^ @ O { @ ?String { T ( txt ) } 1 } }

@ eat sink ? String x → i { ^ ?? x { T s → ( string_len s ) F → 0 } }

@ f b c → i { ^ ? c ( string_len { . ( mkw ) s } ) ( eat { . ( mko ) o } ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
