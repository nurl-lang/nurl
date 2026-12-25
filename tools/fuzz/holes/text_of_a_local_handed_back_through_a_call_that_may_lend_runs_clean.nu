// text_of_a_local_handed_back_through_a_call_that_may_lend_runs_clean: the argument is a view made in the call, which no name tells.
// map: §7.6 | A2 | runs-clean | - | AGORA-1824
$ `stdlib/core/string.nu`

@ pick b c s t → s { ? c { ^ t } {} ^ ( nurl_str_cat t `!` ) }

@ g b c → s { : String a ( string_from `text of its own` ) ^ ( pick c ( string_data a ) ) }

@ main → i { ( nurl_println ( g T ) ) ( nurl_println ( g F ) ) ^ 0 }
