// loop_element_freed_in_one_branch_then_read_after_it: AGORA-1060 — `~ x t { ? … { ( string_free x ) } {} … ( string_len x ) }`: the element read on the path after its release; nurlc refuses it
// Must stay refused by certify: the read after the `if` is on the path that released the element (__named_after), so nurl-cert gives it no empty stand-in.
// map: §2.5 | A2 | rejected | - | AGORA-1060: a loop element read after a branch that released it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `second string, long enough for a heap buffer` ) )
    : ~ i n 0
    ~ x t { ? == n 0 { ( string_free x ) } {} = n + n ( string_len x ) }
    ^ n
}
