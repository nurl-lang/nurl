// fresh_text_beside_a_view_of_the_arms_own_handed_to_a_call_runs_clean: guard: the arm's call is handed both; the fresh one waits for the statement's end, and the view with it.
// map: §2.8 | A1 | runs-clean | - | AGORA-1824
$ `stdlib/core/string.nu`

@ f i d → i {
    : ~ String r ( string_new )
    ? == d 7 {
        : String w ( string_from `a text of the arm's own` )
        = r ( join ( nurl_str_int d ) ( string_data w ) )
        ( join ( nurl_str_int d ) ( string_data w ) )
    } {}
    ^ ( string_len r )
}

@ join s a s b → String { : ~ String o ( string_from a ) ( string_push_str o b ) ^ o }

@ main → i { ^ - ( f 7 ) 24 }
