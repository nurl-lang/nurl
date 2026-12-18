// A call nested in another call's arguments, after rows of the statement:
// `act`'s own pending rows (its `callx` check, and whether `cfg` keeps a view
// of `key`) join the statement's list as words. Before, they were glued onto
// the word before them and read a word out of step: `act`'s `callx` row
// became an `arcx` row of nothing, and its `vpass` row lost its container
// (AGORA-1336). core_ir.sh asks the rows of the walk (NURL_BCK_DUMP).
$ `stdlib/core/string.nu`

: Cfg { String base String token }

@ act Cfg cfg s key → i {
    ^ + ( string_len . cfg base ) ( nurl_str_len key )
}

@ run_simple Cfg cfg s msg i r → i {
    ^ + r ( nurl_str_len msg )
}

@ main → i {
    : Cfg cfg @ Cfg { ( string_from `http://x` ) ( string_from `tok` ) }
    : String key ( string_from `K-1` )
    : ~ i rc 0
    = rc ( run_simple cfg `done` ( act cfg ( string_data key ) ) )
    ( nurl_println_int rc )
    ^ 0
}
