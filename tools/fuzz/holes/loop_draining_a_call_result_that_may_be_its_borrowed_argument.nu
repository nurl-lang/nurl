// loop_draining_a_call_result_that_may_be_its_borrowed_argument: AGORA-1073 — `pick` hands back its argument on some calls and a fresh Vec on the others; a loop that frees the elements of that result would empty `t` on the calls that lent it, and the next loop writes through `t`'s elements; refused: the binding is not a value this function owns outright
// map: §2.5 | A2 | rejected | - | AGORA-1073: a loop moving out the elements of a call's result that is the caller's own on some calls and a borrow of an argument on the others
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
    : ( Vec String ) r ( pick t 1 )
    ~ x r { ( string_free x ) }
    ~ z t { ( string_push_str z ` and a tail` ) }
    ^ 0
}
