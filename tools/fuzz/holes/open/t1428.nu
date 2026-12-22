$ `stdlib/core/string.nu`

: Box { [String s i n }
@ main → i {
    : i z 0
    : ~ Box b @ Box { [String | ( string_from `a long string on the heap` )] 1 }
    : [String row . b s
    = . b s [String | ( string_from `n long string on the heap` )]
    ( nurl_println ( string_data . row z ) )
    ^ 0
}
