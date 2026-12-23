// second_name_of_a_loop_element_freed_over_a_borrowed_vec_runs_clean: AGORA-1073 — `: String y x` then `( string_free y )` in a loop over a borrowed parameter: `y` is a second name of the element, so the call is handed a copy, the element stays, and the caller's next loop writes through it (freeing the element itself, `( string_free x )`, is refused there)
// map: §2.5 | A2 | runs-clean | - | AGORA-1073: a loop's element freed through a second name of it, over a borrowed Vec the caller writes through after: a copy is freed (AGORA-1506)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ drain ( Vec String ) t → v {
    ~ x t {
        : String y x
        ( string_free y )
    }
}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    ( drain t )
    ~ z t { ( string_push_str z ` and a tail` ) ( nurl_println ( string_data z ) ) }
    ^ 0
}
