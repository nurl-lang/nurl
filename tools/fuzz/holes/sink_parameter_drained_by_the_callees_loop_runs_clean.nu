// sink_parameter_drained_by_the_callees_loop_runs_clean: AGORA-1073 guard — a callee that takes a Vec as a `sink` parameter owns it, and its loop may hand every element to a sink: accepted (the borrowed-parameter form is refused)
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a sink parameter's elements moved out by the callee's loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ wipe sink ( Vec String ) t → i {
    : ~ i n 0
    ~ x t {
        = n + n ( string_len x )
        ( string_free x )
    }
    ^ n
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    ( vec_push [String] t ( string_from `second string long enough for a heap buffer here` ) )
    ( nurl_println_int ( wipe t ) )
    ^ 0
}
