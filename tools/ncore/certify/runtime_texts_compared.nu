$ `stdlib/core/string.nu`

@ same s a s b → i { ^ ( nurl_str_eq a b ) }

@ main → i {
    : String t ( string_from `abc` )
    : s v ( string_data t )
    : s w ( nurl_str_cat v `d` )
    : i c ( nurl_str_cmp v w )
    : i a ( nurl_str_starts w v )
    : i z ( nurl_str_ends w `d` )
    : i f ( nurl_str_find w `cd` )
    : i n ( nurl_str_to_int `42` )
    ? != 0 ( same w `abcd` ) { ^ 1 } {}
    ^ + + + + c a z f n
}
