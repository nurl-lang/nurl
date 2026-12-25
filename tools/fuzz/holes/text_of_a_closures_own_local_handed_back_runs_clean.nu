// text_of_a_closures_own_local_handed_back_runs_clean: a closure body kept its own String for ever, or in a join released it under the text it gave.
// map: §7.6 | A2 | runs-clean | - | AGORA-1824
$ `stdlib/core/string.nu`

@ main → i {
    : b c T
    : ( @ s ) f \ → s { : String a ( string_from `text of its own` ) ^ ( string_data a ) }
    : ( @ s ) g \ → s { : String a ( string_from `text of its own` ) ^ ? c { ( string_data a ) } { `lit` } }
    : ( @ s ) h \ → s { : String a ( string_from `text of its own` ) ? c { ( string_data a ) } { `lit` } }
    ( nurl_println ( nurl_str_cat ( f ) `!` ) )
    ( nurl_println ( nurl_str_cat ( g ) `!` ) )
    ( nurl_println ( nurl_str_cat ( h ) `!` ) )
    ^ 0
}
