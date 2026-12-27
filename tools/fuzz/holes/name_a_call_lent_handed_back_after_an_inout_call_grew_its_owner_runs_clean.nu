// name_a_call_lent_handed_back_after_an_inout_call_grew_its_owner_runs_clean: `: String k ( id s )  ( app s )  ^ k`: `app` pushes to `s`, which is the same value after it.
// Twin: accepted before and after.
// AGORA-1916. ASan: clean.
// map: §7.6 | A2 | runs-clean | - | an owner that was grown is the same value: a name of it is handed back
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ id String x → String { ^ x }

@ app inout String x → v { ( string_push_str x ` and some more text behind it` ) }

@ f → String {
    : ~ String s ( mk 1 )
    : String k ( id s )
    ( app s )
    ^ k
}

@ main → i {
    : String p ( f )
    ( nurl_println ( string_data p ) )
    ^ 0
}
