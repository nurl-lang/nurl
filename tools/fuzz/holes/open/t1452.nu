$ `stdlib/core/string.nu`

@ mk s x → String { ^ ( string_from x ) }

@ show String v → v { ( nurl_println ( string_data v ) ) }

@ f b c → v {
    : String x ( mk `x long enough for the heap` )
    : String y ( mk `y long enough for the heap` )
    ( show ? c { : String z ( mk `z long enough for the heap` ) x } y )
}

@ main → i { ( f T ) ^ 0 }
