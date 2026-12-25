// second_name_of_a_parameter_pushed_runs_clean: `: String k p  ( vec_push
// [String] v k )`, p a parameter: the Vec was given the caller's value, and both
// released it (AGORA-1473).
// map: §7.6 | A2 | runs-clean | - | the function takes the parameter over through its second name, and the caller's argument moves into the call
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f String p → i {
    : ( Vec String ) v ( vec_new [String] )
    : String k p
    : ~ String l k
    ( vec_push [String] v l )
    ^ ( vec_len [String] v )
}

@ main → i {
    : String s ( mk 1 )
    ( nurl_println_int ( f s ) )
    ( nurl_println_int ( f ( mk 2 ) ) )
    ^ 0
}
