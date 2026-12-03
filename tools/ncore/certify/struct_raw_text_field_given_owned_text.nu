$ `stdlib/core/string.nu`

: Tok {
    s text
    i n
}

@ main → i {
    : s w `hello`
    : Tok t @ Tok { w 5 }
    ( nurl_println . t text )
    ^ 0
}
