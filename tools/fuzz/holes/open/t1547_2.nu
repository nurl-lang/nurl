$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ same String x → String { ^ x }

@ outer b c → String {
    : ~ String m ( txt )
    ? c {
        : String a ( txt )
        = m ? c ( same a ) a
    } {}
    ^ m
}

@ main → i { ( nurl_println_int + ( string_len ( outer T ) ) ( string_len ( outer F ) ) ) ^ 0 }
