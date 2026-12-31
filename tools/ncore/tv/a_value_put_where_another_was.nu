// (AGORA-2172) A field behind a pointer given another value: the old one is taken out and released,
// and the new one goes with the place.
$ `stdlib/core/string.nu`

: Named { String name i n }

@ rename inout Named x s to → v { = . x name ( string_from to ) }

@ main → i {
    : ~ Named x @ Named { ( string_from `a` ) 1 }
    ( rename x `bcd` )
    ( nurl_println_int ( string_len . x name ) )
    ^ 0
}
