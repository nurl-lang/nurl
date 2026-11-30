// loop_elements_handed_to_a_sink_parameter_of_the_program_runs_clean: AGORA-1060 — `@ eat sink String s`, `~ x t { ( eat x ) }`: each element taken over by a function of the program
// Control for AGORA-1060: a parameter the callee declares `sink` takes the loop element over, and nurlc empties its slot; `t` drops nothing of them. nurl-cert reads each element as given a fresh empty buffer after the call (TRANSLATION_TRUST.md).
// map: §2.5 | A2 | runs-clean | - | AGORA-1060: loop elements each taken over by a `sink` parameter of a function of the program
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `second string, long enough for a heap buffer` ) )
    : ~ i n 0
    ~ x t { = n + n ( eat x ) }
    ( nurl_println_int n )
    ^ 0
}
