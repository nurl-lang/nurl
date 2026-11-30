// loop_draining_a_binding_assigned_a_parameter_on_one_path: AGORA-1073 — `= r t` on one path, `t` a parameter the caller keeps: `r` holds the caller's Vec there, and a loop that frees its elements empties them; the caller writes through them after. Refused: `= r p` makes `r` a borrow of `p`, as `: ~ T r p` does (the assignment recorded nothing, and `r` read as the function's own)
// map: §2.5 | A2 | rejected | - | AGORA-1073: a loop moving out the elements of a binding given a parameter's handle by `=` on one path
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ work ( Vec String ) t i c → v {
    : ~ ( Vec String ) r ( vec_new [String] )
    ? > c 0 {} { = r t }
    ~ x r { ( string_free x ) }
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a long enough string to live on the heap, not inline` ) )
    ( work t 0 )
    ~ z t { ( string_push_str z `tail` ) }
    ^ 0
}
