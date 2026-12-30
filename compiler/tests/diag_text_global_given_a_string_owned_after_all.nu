// diag_text_global_given_a_string_owned_after_all.nu — whether a call may hand
// a string global one that is the caller's to release is known at the end of
// the module: the function comes later in the file, or hands back an argument,
// which here is a string made for the call.
$ `stdlib/core/string.nu`

: ~ s g_text ``

@ same s x → s { ^ x }

@ of_a_later_call i n → v { = g_text ( later n ) }

@ of_a_temporary_handed_back i n → v { = g_text ( same ( nurl_str_int n ) ) }

@ later i n → s { ^ ? == n 0 `none` ( nurl_str_int n ) }

@ main → i { ^ 0 }
