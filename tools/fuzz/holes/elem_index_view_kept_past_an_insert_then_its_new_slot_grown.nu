// elem_index_view_kept_past_an_insert_then_its_new_slot_grown: a view of element 1 by its index, an insert at the front, then element 2 grown
// AGORA-1120: the engine reads a literal index (`c<n>`); an insert may move the elements between slots, so the view is from there one of any element (A2's `.inner`), and growing element 2 - the one it views - ends it.
// map: §2.10 | A2 | rejected | - | a view of element 1 by its index, an insert at the front, then element 2 grown
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ two → ( Vec String ) {
    : ( Vec String ) vs ( vec_new [String] )
    ( vec_push [String] vs ( string_from `short` ) )
    ( vec_push [String] vs ( string_from `second element string long enough for the heap` ) )
    ^ vs
}

@ main → i {
    : ( Vec String ) vs ( two )
    : s d1 ( string_data ( vec_at [String] vs 1 ) )
    ( vec_insert [String] vs 0 ( string_from `zero` ) )
    ( string_push_str ( vec_at [String] vs 2 ) `a long tail that grows the buffer several times over and over and over` )
    ( nurl_println d1 )
    ^ 0
}
