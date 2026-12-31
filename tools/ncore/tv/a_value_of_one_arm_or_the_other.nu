// (AGORA-2177) `picked` binds what one arm hands over or what the other makes: its drop flag is joined
// with it, and is true whichever way a run comes.
$ `stdlib/core/string.nu`

@ found s x → ?String { ^ ? == 0 ( nurl_str_len x ) @ ?String { F } @ ?String { T ( string_from x ) } }

@ picked s x → i {
    : String v ?? ( found x ) { T a → a F → ( string_from `none` ) }
    ^ ( string_len v )
}

@ main → i {
    ( nurl_println_int ( picked `ab` ) )
    ( nurl_println_int ( picked `` ) )
    ^ 0
}
