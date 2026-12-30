// text_global_given_a_temporary_the_call_hands_back: `= g_text ( same ( nurl_str_int n ) )`, `same` handing back its argument
// Kept: the global would own a string the next store frees, or nobody would.
// map: §2.13 | A2 | rejected | - | AGORA-2078: a call's own temporary handed back into a string global
$ `stdlib/core/string.nu`

: ~ s g_text ``

@ same s x → s { ^ x }

@ set i n → v { = g_text ( same ( nurl_str_int n ) ) }

@ main → i {
    ( set 1234567 )
    ( set 7654321 )
    ( nurl_println g_text )
    ^ 0
}
