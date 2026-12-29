$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ str i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ lens String q → ( @ i ) { ^ \ → i { ^ ( string_len q ) } }

@ main → i {
    : ~ ( Vec String ) c ( vec_new [String] )
    ( vec_push [String] c ( str 1 ) )
    : ( @ ( @ i ) ) g \ → ( @ i ) { ^ ( lens ( vec_at [String] c 0 ) ) }
    : ( @ i ) r ( g )
    ( vec_set [String] c 0 ( str 9 ) )
    ( nurl_println_int ( r ) )
    ^ 0
}
