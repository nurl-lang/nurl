$ `stdlib/core/string.nu`

: Mm { String t i n }

@ set inout Mm x → v { = . x t ( string_from `new` ) }

@ main → i {
    : Mm m @ Mm { ( string_from `old` ) 1 }
    : ~ Mm h m
    ( set h )
    ( nurl_println ( string_data . h t ) )
    ^ 0
}
