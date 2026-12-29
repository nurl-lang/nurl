$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ two ( @ i ( Vec String ) ) g ( Vec String ) v ( Vec String ) z → i {
    : s w ( string_data ( vec_at [String] v 0 ) )
    : i n ( g z )
    ( nurl_println w )
    ^ n
}

@ main → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) )
    ^ ( two \ ( Vec String ) x → i { ( vec_set [String] x 0 ( mk 7 ) ) ^ 0 } v v ) }
