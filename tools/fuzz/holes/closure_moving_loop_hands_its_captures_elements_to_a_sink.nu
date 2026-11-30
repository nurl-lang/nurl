// closure_moving_loop_hands_its_captures_elements_to_a_sink: AGORA-1073 — a closure's `~ x t { ( eat x ) }` over its captured Vec: refused, the capture is the maker's and would be left with emptied elements (it was a runs-clean guard of AGORA-479, run twice over the emptied slots)
// map: §2.5 | A2 | rejected | - | AGORA-1073: a closure whose loop moves its captured Vec's elements out (was AGORA-479's runs-clean guard)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string long enough for a heap buffer here` ) )
    ( vec_push [String] t ( string_from `second string long enough for a heap buffer here` ) )
    : ( @ v ) wipe \ → v { ~ x t { ( eat x ) } }
    ( wipe )
    ( wipe )
    ^ 0
}
