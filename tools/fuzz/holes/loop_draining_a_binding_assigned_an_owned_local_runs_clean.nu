// loop_draining_a_binding_assigned_an_owned_local_runs_clean: AGORA-1073 guard — `= r own`, `own` a local the function owns: the handle moves to `r`, which is the function's own, and a loop may move its elements out (only an assignment from a parameter the caller keeps makes a borrow)
// map: §2.5 | A2 | runs-clean | - | AGORA-1073 guard: a binding given an owned local's handle by `=`, then drained by a loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Holder { ( Vec String ) items i n }

@ work ( Vec String ) t Holder h i c → v {
    : ( Vec String ) own ( vec_new [String] )
    ( vec_push [String] own ( string_from `c long enough string to live on the heap, not inline` ) )
    : ~ ( Vec String ) r ( vec_new [String] )
    = r own
    ~ x r { ( string_free x ) }
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a long enough string to live on the heap, not inline` ) )
    : ~ ( Vec String ) hv ( vec_new [String] )
    ( vec_push [String] hv ( string_from `b long enough string to live on the heap, not inline` ) )
    : Holder h @ Holder { hv 1 }
    ( work t h 0 )
    ~ z t { ( string_push_str z `tail` ) }
    ~ z . h items { ( string_push_str z `tail` ) }
    ^ 0
}
