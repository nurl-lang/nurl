// diag_argument_read_after_a_second_name_took_it.nu — the caller of a function
// that pushes its parameter under a second name has given its value away: read
// after the call, it is a use after a move, as where the function pushes the
// parameter by its own name. (AGORA-1497)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ ln String x → i { ^ ( string_len x ) }

@ keep String p → i { : ( Vec String ) v ( vec_new [String] ) : String z p ( vec_push [String] v z ) ^ ( vec_len [String] v ) }

@ main → i {
    : String a ( ms 1 )
    : i n ( keep a )
    ( nurl_println_int + n ( ln a ) )
    ^ 0
}
