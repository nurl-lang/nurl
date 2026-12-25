// name_given_another_value_on_one_path_then_pushed_runs_clean: a `: ~` second
// name of a parameter given a value of its own on one path, then pushed: its own
// value moves, the caller's is copied (AGORA-1473).
// map: §7.6 | A2 | runs-clean | - | …or of a value of its own on one path: that one moves
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f String p b c → i {
    : ( Vec String ) v ( vec_new [String] )
    : ~ String k p
    ? c { = k ( mk 2 ) } {}
    ( vec_push [String] v k )
    ^ ( vec_len [String] v )
}

@ main → i {
    : String s ( mk 1 )
    ( nurl_println_int + ( f s > ( nurl_argc ) 0 ) ( f s < ( nurl_argc ) 0 ) )
    ( nurl_println_int ( string_len s ) )
    ^ 0
}
