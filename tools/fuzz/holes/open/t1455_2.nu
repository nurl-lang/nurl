$ `stdlib/core/string.nu`

@ eat sink String a → v { ( nurl_println ( string_data a ) ) }

@ f b c → v {
    : String x ( string_from `x long string on the heap` )
    : String y ( string_from `y long string on the heap` )
    : ~ String w x
    ? c { = w y } {}
    ( eat w )
}

@ main → i { ( f F ) ( f T ) ^ 0 }
