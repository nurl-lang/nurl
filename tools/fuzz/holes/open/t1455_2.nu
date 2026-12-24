$ `stdlib/core/string.nu`

: W { String a String b i n }

@ t s x → String { ^ ( string_from ( nurl_str_cat x ` and more text that is on the heap` ) ) }

@ main → i {
    : ~ W m @ W { ( t `a` ) ( t `b` ) 1 }
    : ~ W c m
    = . c a ( t `c` )
    = m @ W { ( t `d` ) ( t `e` ) 1 }
    ( nurl_println ( string_data . c b ) )
    ^ 0
}
