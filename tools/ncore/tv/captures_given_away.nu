// (AGORA-2107) A closure over two values that cannot be copied, and a text that can: the copy of
// its environment takes the text's copy, and the two are the first environment's no more, each by
// its own mark there.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: Once { String tag i n }

% Drop Once { @ drop Once o → v { ( nurl_println ( string_data . o tag ) ) } }

@ once s tag → Once { ^ @ Once { ( string_from tag ) 1 } }

@ size → ( @ i ) {
    : Once a ( once `first` )
    : Once b ( once `second` )
    : String t ( string_from `text` )
    ^ \ → i { ^ + + . a n . b n ( string_len t ) }
}

@ main → i {
    : ( @ i ) f ( size )
    ( nurl_println_int ( f ) )
    ^ 0
}
