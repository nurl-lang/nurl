// callee_moving_its_borrowed_parameters_loop_elements_out: AGORA-1073 — `( wipe t )` whose loop hands the elements of its borrowed parameter to a sink: refused in `wipe`, the caller would get `t` back with emptied elements (it was a runs-clean guard of agora #588: the slots read as empty Strings, and a write through one faulted)
// map: §2.5 | A2 | rejected | - | AGORA-1073: a callee whose loop moves the elements of its borrowed parameter out (was agora #588's runs-clean guard)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ wipe ( Vec String ) t → v { ~ x t { ( string_free x ) } }

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    ( vec_push [String] t ( string_from `second string long enough for a heap buffer here` ) )
    : s v ( string_data ( vec_at [String] t 1 ) )
    ( nurl_println v )
    ( wipe t )
    ( nurl_println_int ( vec_len [String] t ) )
    ^ 0
}
