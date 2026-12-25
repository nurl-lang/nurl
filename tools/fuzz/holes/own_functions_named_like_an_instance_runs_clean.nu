// own_functions_named_like_an_instance: `@ vec_get__first ( Vec String ) v`, `@ vec_push__all …` of the program's own: taken by their names for instances of the library's functions, they left what they own to nobody.
// Closed: what a function is, is asked of nurlc's own records and not of its name (agora #1552).
// main (before this PR): LeakSanitizer.
// map: §7.6 | A2 | runs-clean | - | a program's own function named like an instance
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mem_dup__text sink String x → i { ^ ( string_len x ) }

@ vec_free__one sink ( Vec String ) v i k → i { ^ + k ( vec_len [String] v ) }

@ vec_get__first ( Vec String ) v i k → String { ^ ? > ( vec_len [String] v ) k ( string_from ( string_data ( vec_at [String] v k ) ) ) ( mk 0 ) }

@ vec_push__all inout ( Vec String ) v sink String x → i { ( vec_push [String] v x ) ^ ( vec_len [String] v ) }

@ vec_at__text ( Vec String ) v i k → String { ^ ( mk k ) }

@ alloc__text i n → s { ^ ( nurl_str_cat `made here ` ( nurl_str_int n ) ) }

@ slice_from_vec__len ( Vec String ) v → String { ^ ( mk ( vec_len [String] v ) ) }

@ main → i {
    : ~ ( Vec String ) v ( vec_new [String] )
    : i a ( vec_push__all v ( mk 1 ) )
    : i b ( vec_push__all v ( mk 22 ) )
    : String f ( vec_get__first v 1 )
    : i c + ( string_len f ) ( string_len ( vec_get__first v 7 ) )
    : i d ( mem_dup__text ( vec_at__text v 1 ) )
    : s t ( alloc__text 5 )
    : i e + ( nurl_str_len t ) ( string_len ( slice_from_vec__len v ) )
    : i g ( vec_free__one v 3 )
    ( nurl_println_int + + + a b c + + d e g )
    ^ 0
}
