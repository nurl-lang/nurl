$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a long string on the heap` ) }

@ eat sink String s → v {}

@ g i k → v {
    : ~ String m ( text )
    ? > k 0 { : String e ? > k 0 m ( text ) ( eat m ) } {}
}

@ main → i { ( g 0 ) ( g 1 ) ^ 0 }
