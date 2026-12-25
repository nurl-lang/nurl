// second_name_of_an_owned_local_returned_runs_clean: a second name of an owned local string handed back: the string leaves with it (AGORA-1757).
// map: FnOK | A1 | runs-clean | h116 | second name of an owned local string returned
$ `stdlib/core/string.nu`

@ f s a → s {
    : s x ( nurl_str_cat a `-tail` )
    : s y x
    ^ y
}

@ main → i {
    : s r ( f `head` )
    ( nurl_print r ) ( nurl_print `\n` )
    ^ 0
}
