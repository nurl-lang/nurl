// loop_element_freed_then_grown_in_the_same_round: AGORA-1060 — `~ x t { ( string_free x ) ( string_push_str x `a` ) }`: the element written after its release; nurlc refuses it (use of a moved value)
// Must stay refused by certify: nurl-cert gives a released element an empty buffer only where nothing on a path after the release names it (__consume_path_ok), so the empty stand-in is never written through.
// map: §2.5 | A2 | rejected | - | AGORA-1060: a loop element written through after its release in the same round
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `second string, long enough for a heap buffer` ) )
    ~ x t { ( string_free x ) ( string_push_str x `a` ) }
    ^ 0
}
