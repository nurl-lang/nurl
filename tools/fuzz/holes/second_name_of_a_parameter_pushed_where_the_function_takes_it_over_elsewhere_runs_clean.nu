// second_name_of_a_parameter_pushed_where_the_function_takes_it_over_elsewhere_runs_clean:
// a parameter pushed by name on one path and under a second name on the other:
// the function owns it, and one value goes one way on each (beside AGORA-1473).
// map: §7.6 | A2 | runs-clean | - | …where another path takes the parameter over: handed on, no copy left behind
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f String p b c → i {
    : ( Vec String ) v ( vec_new [String] )
    : String k p
    ? c { ( vec_push [String] v p ) } { ( vec_push [String] v k ) }
    ^ ( vec_len [String] v )
}

@ main → i {
    ( nurl_println_int ( f ( mk 1 ) > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f ( mk 1 ) < ( nurl_argc ) 0 ) )
    ^ 0
}
