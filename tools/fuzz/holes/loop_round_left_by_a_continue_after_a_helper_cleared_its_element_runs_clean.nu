// loop_round_left_by_a_continue_after_a_helper_cleared_its_element_runs_clean: AGORA-1058 — `~ r vv { ( wipe r ) ? … { continue } {} … }`: the round is left by `continue` after the helper cleared its element; the loop goes on
// The shape the fix must keep: nurlc's loop element never leaves its slot, so a loop left while a helper's change to the element is done keeps the element in the container (AGORA-1058).
// main 79b43d4: runs clean.
// map: §2.5 | A2 | runs-clean | - | AGORA-1058: a loop round left by a continue after a helper cleared its element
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
        ? == ( vec_len [String] r ) 0 { continue } {}
        ( vec_push [String] r ( string_from `again a string long enough for a heap buffer` ) )
    }
    ^ - ( vec_len [( Vec String )] vv ) 2
}
