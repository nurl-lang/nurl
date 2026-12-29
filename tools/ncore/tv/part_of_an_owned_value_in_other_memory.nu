// (AGORA-2006) Two functions that own a String: `eat` its parameter, `own` a binding.
// selftest.sh puts the value, or its one pointer, into a block of the heap and frees what
// it reads back out of it, with the function's own release left in.
$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ own i k → i {
    : String s ( string_from `abc` )
    ^ + k ( string_len s )
}

@ main → i { ^ - + ( eat ( string_from `xy` ) ) ( own 1 ) 6 }
