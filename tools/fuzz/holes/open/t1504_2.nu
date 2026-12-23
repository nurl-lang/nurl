$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a long string on the heap` ) }

@ g i k → v {
    : ~ String m ( text )
    { : String e ? > k 0 m ( text ) = m ( text ) ( nurl_println_int ( string_len e ) ) }
    ( nurl_println_int ( string_len m ) )
}

@ main → i { ( g 0 ) ( g 1 ) ^ 0 }
