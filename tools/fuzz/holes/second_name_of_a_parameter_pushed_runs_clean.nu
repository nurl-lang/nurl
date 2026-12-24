// second_name_of_a_parameter_pushed_runs_clean: `: String k p  ( vec_push
// [String] v k )`, p a parameter: the Vec was given the caller's value, and both
// released it (AGORA-1473).
// map: §7.6 | A2 | runs-clean | - | a second name of a parameter the function only reads: the container is given a copy
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f String p → i {
    : ( Vec String ) v ( vec_new [String] )
    : String k p
    : ~ String l k
    ( vec_push [String] v k )
    ( vec_push [String] v l )
    ^ + ( vec_len [String] v ) ( string_len k )
}

@ main → i {
    : String s ( mk 1 )
    ( nurl_println_int ( f s ) )
    ( nurl_println_int ( string_len s ) )
    ^ 0
}
