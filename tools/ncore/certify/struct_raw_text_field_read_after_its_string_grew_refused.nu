$ `stdlib/core/string.nu`

: Tok {
    s text
    i n
}

@ main → i {
    : ~ String src ( string_from `hello` )
    : Tok t @ Tok { ( string_data src ) 5 }
    ( string_push_str src ` and a long tail that grows the buffer several times over and over` )
    ( nurl_println . t text )
    ^ 0
}
