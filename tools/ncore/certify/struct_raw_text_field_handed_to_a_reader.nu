$ `stdlib/core/string.nu`

: Tok {
    s text
    i n
}

@ show Tok t → v { ( nurl_println . t text ) }

@ main → i {
    : String src ( string_from `hello` )
    : Tok t @ Tok { ( string_data src ) 5 }
    ( show t )
    ^ 0
}
