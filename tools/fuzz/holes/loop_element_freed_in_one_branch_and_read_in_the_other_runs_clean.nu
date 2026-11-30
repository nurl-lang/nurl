// loop_element_freed_in_one_branch_and_read_in_the_other_runs_clean: AGORA-1060 — `~ x t { ? … { ( string_free x ) } { … ( string_len x ) } … }`: the read is in the other branch, not after the release
// Control for AGORA-1060: the `else` arm runs instead of the release, so the element is named on no path after it (__named_after skips the branch beside it); certify accepts it.
// map: §2.5 | A2 | runs-clean | - | AGORA-1060: a loop element released in one branch and read in the other
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `second string, long enough for a heap buffer` ) )
    : ~ i n 0
    ~ x t { ? == n 0 { ( string_free x ) } { = n + n ( string_len x ) } = n + n 1 }
    ^ n
}
