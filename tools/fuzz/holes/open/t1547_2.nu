$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ outer b c → String {
    : ~ String m ( txt )
    ? c {
        : String a ( txt )
        : String b ( txt )
        = m { ? c a b }
    } {}
    ^ m
}

@ main → i { ( nurl_println_int + ( string_len ( outer T ) ) ( string_len ( outer F ) ) ) ^ 0 }
