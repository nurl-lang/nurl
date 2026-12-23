$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

: B { String s i k }

@ eat sink String x → v {}

@ both b c → i {
    : B w @ B { ( txt ) 1 }
    : String k ? c . w s . w s
    ( eat k )
    ^ 1
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
