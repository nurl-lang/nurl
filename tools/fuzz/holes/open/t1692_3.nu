$ `stdlib/core/string.nu`

: S { String s i n }

: Box { S x i k }

@ mk i n → S { ^ @ S { ( string_from `a text of its own, long enough` ) n } }

@ f b c S p → Box { : S e ? c p ( mk 2 ) ^ @ Box { e 1 } }

@ main → i {
    : S p ( mk 1 )
    { : Box r ( f T p ) ( nurl_println_int ( string_len . . r x s ) ) }
    ^ ? > ( string_len . p s ) 0 0 1
}
