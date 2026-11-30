// second_name_of_a_loop_element_freed_over_a_borrowed_vec: AGORA-1073 — `: String y x` then `( string_free y )` in a loop over a borrowed parameter: `y` is a second name of the element, and freeing it would empty the caller's slot, which the caller's next loop writes through; refused (the reference checker took the element out through the alias and missed the loop)
// map: §2.5 | A2 | rejected | - | AGORA-1073: a loop's element freed through a second name of it, over a borrowed Vec the caller writes through after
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
    ~ z t { ( string_push_str z ` and a tail` ) }
    ^ 0
}
