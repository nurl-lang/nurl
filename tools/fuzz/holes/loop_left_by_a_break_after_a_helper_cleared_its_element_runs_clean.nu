// loop_left_by_a_break_after_a_helper_cleared_its_element_runs_clean: AGORA-1058 — `~ r vv { ( wipe r ) ? … { break } {} }`: the loop is left by `break` while the helper has its element; the container keeps both rows
// The shape the fix must keep: nurlc's loop element never leaves its slot, so a loop left while a helper's change to the element is done keeps the element in the container (AGORA-1058).
// main 79b43d4: runs clean.
// map: §2.5 | A2 | runs-clean | - | AGORA-1058: a loop left by a break after a helper cleared its element
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ wipe ( Vec String ) v → v { ( vec_clear [String] v ) }

@ main → i {
    : ( Vec ( Vec String ) ) vv ( vec_new [( Vec String )] )
    : ~ ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ( vec_push [( Vec String )] vv t )
    : ~ ( Vec String ) t2 ( vec_new [String] )
    ( vec_push [String] t2 ( string_from `a second string long enough for a heap buffer` ) )
    ( vec_push [( Vec String )] vv t2 )
    ~ r vv {
        ( wipe r )
        ? == ( vec_len [String] r ) 0 { break } {}
    }
    ^ - ( vec_len [( Vec String )] vv ) 2
}
