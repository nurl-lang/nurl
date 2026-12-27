// name_a_call_lent_handed_back_after_an_inout_call_replaced_its_owner_refused: `: String k ( id s )  ( chg s )  ^ k`: `chg` gives `s` a new value, and the text `k` names is gone.
// Closed: `^ k` handed the released text to the caller. `( eat k )` in its place was refused.
// AGORA-1916. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a name that is handed back is read there: its owner must still hold the value
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ id String x → String { ^ x }

@ chg inout String x → v { = x ( mk 8 ) }

@ f → String {
    : ~ String s ( mk 1 )
    : String k ( id s )
    ( chg s )
    ^ k
}

@ main → i {
    : String p ( f )
    ( nurl_println ( string_data p ) )
    ^ 0
}
