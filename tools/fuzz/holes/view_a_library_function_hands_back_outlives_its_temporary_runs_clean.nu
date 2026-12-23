// view_a_library_function_hands_back_outlives_its_temporary_runs_clean.nu: a
// `Json` made in the argument of `json_str_data` was released when that call
// returned, and the string read out of it was read after that - by another
// call, by one that copies it, out of a join. The same function written in
// the program was right: nobody answered for a library function that uses no
// raw memory.
// map: §1 | A2 | runs-clean | - | AGORA-1464: a view a library function hands back of a temporary argument, used by the call around it
$ `stdlib/ext/json.nu`
$ `stdlib/core/string.nu`

@ made s x → Json { ^ ( json_str_lit x ) }

@ joined Json j b c → i {
    : String p ( string_from ( json_str_data ? c j ( made `the other one, on the heap` ) ) )
    ^ ( string_len p )
}

@ field Json j → i {
    ^ ( nurl_str_len ( json_str_data ?? ( json_obj_get j `name` ) { T v → v F → ( made `no name, and on the heap` ) } ) )
}

@ main → i {
    : ~ i bad 0
    ? != ( nurl_str_len ( json_str_data ( made `a string on the heap` ) ) ) 20 { = bad 1 } {}
    : Json j ( made `a string of the caller's` )
    ? != ( joined j T ) 24 { = bad 2 } {}
    ? != ( joined j F ) 26 { = bad 3 } {}
    ? != ( field j ) 24 { = bad 4 } {}
    ? != bad 0 { ( nurl_eprintln `probe check failed: a view read another text than its Json holds` ) } {}
    ^ 0
}
