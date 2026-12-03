$ `stdlib/core/string.nu`

: Tok {
    s text
    i n
}

@ main → i {
    : String src ( string_from `hello` )
    : Tok t @ Tok { ( string_data src ) 5 }
    ( nurl_println . t text )
    ^ 0
}
