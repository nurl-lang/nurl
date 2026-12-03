// elem_index_view_kept_past_a_swap_in_a_loop_then_its_new_slot_grown: element 0 grown and elements 0 and 2 swapped each round, a view of element 2 by its index read after
// AGORA-1120: growing element 0 keeps a view of element 2 by its index (A2's `.dropInAt 0` keeps `.innerAt 2`), but the swap moves the elements between slots: the view, kept by its index once, ends there (A2's `.realloc` ends `.innerAt`), and the next round grows the element it views.
// map: §2.10 | A2 | rejected | - | element 0 grown and elements 0 and 2 swapped each round, a view of element 2 by its index read after
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ three → ( Vec String ) {
    : ( Vec String ) vs ( vec_new [String] )
    ( vec_push [String] vs ( string_from `short` ) )
    ( vec_push [String] vs ( string_from `second element string long enough for the heap` ) )
    ( vec_push [String] vs ( string_from `third element string long enough for the heap` ) )
    ^ vs
}

@ main → i {
    : ( Vec String ) vs ( three )
    : s d2 ( string_data ( vec_at [String] vs 2 ) )
    : ~ i k 0
    ~ < k 3 {
        ( string_push_str ( vec_at [String] vs 0 ) `a long tail that grows the buffer several times over and over and over` )
        ( vec_swap [String] vs 0 2 )
        = k + k 1
    }
    ( nurl_println d2 )
    ^ 0
}
