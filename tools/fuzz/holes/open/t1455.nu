$ `stdlib/core/string.nu`

: FF { String ff i n }

@ g → String {
    : FF z @ FF { ( string_from `a long string on the heap` ) 1 }
    : String x ( string_from `x long string on the heap` )
    : ~ String w x
    = w . z ff
    ^ w
}

@ main → i { : String k ( g ) ( nurl_println ( string_data k ) ) ^ 0 }
