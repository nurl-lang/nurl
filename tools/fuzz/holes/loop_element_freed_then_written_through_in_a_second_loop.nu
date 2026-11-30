// map: §2.5 | A2 | rejected | - | AGORA-1073: a String element a loop freed, pushed into by a second loop over the Vec
// AGORA-1073 (closed): refused - the loop that frees its elements takes `t` over, and `t` is moved after it (main c495f20: accepted; the second loop pushed through the emptied slot's null handle, a store through data pointer 0)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ~ x t { ( string_free x ) }
    ~ y t { ( string_push_str y `pushed` ) }
    ^ 0
}
