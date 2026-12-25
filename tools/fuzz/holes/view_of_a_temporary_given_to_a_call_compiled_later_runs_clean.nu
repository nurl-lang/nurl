// view_of_a_temporary_given_to_a_call_compiled_later_runs_clean: `( keep ( string_data ( later ( string_data ( num y ) ) ) ) )`, `later` declared further down and recursive functions handing their own result on: the temporary is released after the call that read it, or by the one further out where that one hands it back, whichever the final summaries say.
// A right program that github#3769 refused on its way: the call further out was put in the place of the one that released it.
// map: §1 Temporaries | A2 | runs-clean | - | AGORA-1833
$ `stdlib/core/string.nu`

@ num i x → String { : String o ( string_new ) ( string_push_int o x ) ^ o }

@ seq s a s b → String {
    ? == 0 ( nurl_str_len b ) { ^ ( string_from a ) } {}
    ^ ( later a b )
}

@ edit i y s op → String {
    ? == y 1 { ^ ( later ( string_data ( num y ) ) op ) } {}
    ^ ( later op ( string_data ( num y ) ) )
}

@ outer i y s rest → String {
    ^ ( seq ( string_data ( edit y ( string_data ( one ( string_data ( num y ) ) ) ) ) ) rest )
}

@ nest i k s st → String {
    ? > k 3 { ^ ( later ( string_data ( num k ) ) st ) } {}
    ? == k 2 {
        : String fo ( later ( string_data ( num k ) ) st )
        ^ ( nest + k 1 ( string_data fo ) )
    } {}
    ^ ( nest + k 1 ( string_data ( later ( string_data ( num k ) ) st ) ) )
}

@ one s a → String { ^ ( later a `+` ) }

@ later s a s b → String { : String o ( string_from a ) ( string_push_str o b ) ^ o }

@ main → i {
    ( nurl_println ( string_data ( outer 1 `r` ) ) )
    ( nurl_println ( string_data ( outer 2 `` ) ) )
    ( nurl_println ( string_data ( nest 0 `.` ) ) )
    ^ 0
}
