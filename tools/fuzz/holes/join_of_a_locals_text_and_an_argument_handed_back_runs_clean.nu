// join_of_a_locals_text_and_an_argument_handed_back_runs_clean: `^ ( string_data a )` was copied, the same view in an arm was not.
// map: §7.6 | A2 | runs-clean | - | AGORA-1824: the engine says of the `^` that the caller is given a copy, and the copy is made there
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `text of its own` ) }

@ a1 s nm b c → s { : String a ( mk ) ^ ? c { ( string_data a ) } { nm } }

@ a2 s nm ? i q → s { : String a ( mk ) ^ ?? q { T e → { nm } F → { ( string_data a ) } } }

@ a3 s nm b c → s { : String a ( mk ) ? c { ( string_data a ) } { nm } }

@ a5 s nm b c → s { : String a ( mk ) : ~ s v nm = v ( string_data a ) ^ ? c { v } { nm } }

@ of String z → s { ^ ( string_data z ) }

@ a6 s nm b c → s { : String a ( mk ) ^ ? c { ( of a ) } { nm } }

@ main → i {
    ( nurl_println ( a1 `o` T ) ) ( nurl_println ( a1 `o` F ) )
    ( nurl_println ( a2 `o` @ ?i { F } ) ) ( nurl_println ( a2 `o` @ ?i { T 1 } ) )
    ( nurl_println ( a3 `o` T ) ) ( nurl_println ( a5 `o` T ) ) ( nurl_println ( a6 `o` T ) )
    ^ 0
}
