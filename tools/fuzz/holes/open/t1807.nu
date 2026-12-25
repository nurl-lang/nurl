$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ pick ( Vec K ) v b c → ?K {
    ? c { ^ ( vec_get [K] v 0 ) } {}
    ^ @ ?K { T ( mk 2 ) }
}

@ q b c → i {
    : ~ K r ( mk 5 )
    : ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( mk 1 ) )
    : ?K o ( pick v c )
    : K y ?? o { T e → e F → ( mk 7 ) }
    = r y
    ^ . r n
}

@ main → i {
    ( nurl_println_int ( q T ) )
    ( nurl_println_int ( q F ) )
    ^ 0
}
