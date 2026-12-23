$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: C { String s ( Vec C ) kids i n }

@ mk i n → C {
    : ( Vec C ) k ( vec_new [C] )
    ? > n 0 { ( vec_push [C] k ( mk - n 1 ) ) } {}
    ^ @ C { ( string_from `a long string on the heap` ) k n }
}

@ go → i {
    : ~ C c ( mk 3 )
    = c ( vec_at [C] . c kids 0 )
    ^ ( string_len . c s )
}

@ main → i { ( nurl_println_int ( go ) ) ^ 0 }
