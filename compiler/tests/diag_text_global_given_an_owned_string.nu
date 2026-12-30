// diag_text_global_given_an_owned_string.nu — a mutable string global owns
// nothing in safe code. One given what a call hands back is refused where that
// may be the caller's to release: a fresh string on some path, a join, a
// closure's result. (Told at the end of the module:
// diag_text_global_given_a_string_owned_after_all.nu. What a call only ever
// lends: text_global_given_a_lent_string.nu.)
$ `stdlib/core/string.nu`

: ~ s g_text ``

@ may i n → s { ^ ? == n 0 `none` ( nurl_str_int n ) }

@ of_a_call i n → v { = g_text ( may n ) }

@ of_a_join i n → v { = g_text ? == n 0 ( may 0 ) `some` }

@ of_a_closure i n → v {
    : ( @ s i ) f \ i k → s { ^ ( nurl_str_int k ) }
    = g_text ( f n )
}

@ main → i { ^ 0 }
