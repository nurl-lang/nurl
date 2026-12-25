// function_named_as_vec_get_with_more_letters_runs_clean: a program's `vec_get_name` was taken for the library's `vec_get`, whose option is a lend.
// Closed (AGORA-1612): the library's `vec_get` is told by its whole name and its file (__is_vec_get), not by the letters a name begins with.
// main 5868ee52f: what `vec_get_name` makes is released by nobody (LeakSanitizer).
// map: §7.6 | A2 | runs-clean | - | whether a result is lent is the callee's own answer, whatever it is called
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ vec_get_name i k → String { ^ ( string_from ( nurl_str_cat `a name that is long enough ` ( nurl_str_int k ) ) ) }

@ vec_getter ( Vec String ) v i k → ?String { ^ @ ?String { T ( vec_get_name k ) } }

@ main → i {
    : String a ( vec_get_name 1 )
    ( nurl_println ( string_data a ) )
    : ( Vec String ) v ( vec_new [String] )
    ?? ( vec_getter v 2 ) { T x → { ( nurl_println ( string_data x ) ) } F → {} }
    ^ 0
}
