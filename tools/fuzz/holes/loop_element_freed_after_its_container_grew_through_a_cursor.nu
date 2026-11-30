// loop_element_freed_after_its_container_grew_through_a_cursor: AGORA-1073 — the container grows through a second name inside the loop that frees its element: refused, the loop took the container over where it started and that name ended (it was a runs-clean guard of agora #587's slot lookup)
// map: §2.5 | A2 | rejected | - | AGORA-1073: the container grown through a second name inside a loop that moves its element out (was agora #587's runs-clean guard)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ( vec_push [String] t ( string_from `a second string long enough for a heap buffer` ) )
    : ~ ( Vec String ) cur t
    ~ x t {
        : ~ i n 0
        ~ < n 64 { ( vec_push [String] cur ( string_from `grow` ) ) = n + n 1 }
        ( string_free x )
        break
    }
    ^ 0
}
