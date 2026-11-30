// loop_draining_a_binding_of_a_mixed_call_result_given_a_fresh_value_runs_clean: AGORA-1073 guard — `r` was bound from a call that hands back its argument on some calls, then given a fresh Vec: what it holds now is its own, and a loop may move its elements out (the reference checker went by the binding's history and refused it)
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a binding of a mixed call result given a fresh value, then drained by a loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ pick ( Vec String ) a i c → ( Vec String ) {
    ? > c 0 { ^ a } {}
    : ( Vec String ) f ( vec_new [String] )
    ( vec_push [String] f ( string_from `a fresh string long enough for a heap buffer` ) )
    ^ f
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    : ~ ( Vec String ) r ( pick t 1 )
    = r ( vec_new [String] )
    ( vec_push [String] r ( string_from `another string long enough for a heap buffer` ) )
    ~ x r { ( string_free x ) }
    ~ z t { ( string_push_str z ` and a tail` ) }
    ^ 0
}
