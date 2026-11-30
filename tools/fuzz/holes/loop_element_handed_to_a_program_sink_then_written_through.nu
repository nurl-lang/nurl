// map: §2.5 | A2 | rejected | - | AGORA-1073: a String element a loop handed to a program's sink, cleared by a second loop over the Vec
// AGORA-1073 (closed): refused - `eat` takes each element, so the loop takes `t` over and `t` is moved after it (main c495f20: accepted; `string_clear` wrote its terminator through the emptied slot's null handle)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ eat sink String s → v {}

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ~ x t { ( eat x ) }
    ~ y t { ( string_clear y ) }
    ^ 0
}
