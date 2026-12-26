$ `stdlib/core/string.nu`
// A parameter is what its name means in the whole body, also where a global has
// the same name: a constant, a changing global, one that owns something, one set
// at start.
: i K 7
: s TITLE `title`
: ~ i level 1
: ~ String kept 0
: ~ s word `global`
: | Shade { Dark Light }

@ constant i K → i { ^ + K 1 }

@ text s TITLE → s { ^ TITLE }

@ changing i level → i { ^ * level 2 }

@ owning String kept → i { ^ ( string_len kept ) }

@ out inout i K → v { = K + K 1 }

@ taken sink String kept → String { ( string_push_str kept `!` ) ^ kept }

@ words s word → i { ^ ( nurl_str_len word ) }

@ in_a_closure i K → i {
    : ( @ i i ) c \ i level → i { ^ + level K }
    ^ ( c 10 )
}

@ below i LAST → i { ^ LAST }

: i LAST 99

@ main → i {
    ( nurl_println_int ( constant 1 ) )
    ( nurl_println ( text `given` ) )
    ( nurl_println_int ( changing 21 ) )
    ( nurl_println_int ( owning ( string_from `abc` ) ) )
    : ~ i n 4
    ( out n )
    ( nurl_println_int n )
    ( nurl_println ( string_data ( taken ( string_from `mine` ) ) ) )
    ( nurl_println_int ( words `four` ) )
    ( nurl_println_int ( in_a_closure 5 ) )
    ( nurl_println_int ( below 6 ) )
    ( nurl_println_int + K level )
    ^ 0
}
