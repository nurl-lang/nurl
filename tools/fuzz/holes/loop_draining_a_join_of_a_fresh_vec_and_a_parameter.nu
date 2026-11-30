// loop_draining_a_join_of_a_fresh_vec_and_a_parameter: AGORA-1073 — `: ( Vec String ) r ? c ( vec_new ) t`: `r` is a fresh Vec on one arm and the caller's on the other; a loop that frees its elements empties the caller's there. Refused: the binding is not a value the function owns outright
// map: §2.5 | A2 | rejected | - | AGORA-1073: a loop moving out the elements of a join of a fresh Vec and a parameter
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ work ( Vec String ) t i c → v {
    : ( Vec String ) r ? > c 0 ( vec_new [String] ) t
    ~ x r { ( string_free x ) }
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a long enough string to live on the heap, not inline` ) )
    ( work t 0 )
    ~ z t { ( string_push_str z `tail` ) }
    ^ 0
}
