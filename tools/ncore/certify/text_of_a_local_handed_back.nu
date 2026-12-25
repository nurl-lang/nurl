// (AGORA-1669) The text of a local handed back: nurlc copies it before the
// local ends, out of a function and out of a block.
$ `stdlib/core/string.nu`

@ plain → s {
    : String x ( string_from `text of a local` )
    ^ ( string_data x )
}

@ block → s {
    ^ {
        : String x ( string_from `text of a block` )
        ( string_data x )
    }
}

@ main → i { ^ - ( nurl_str_len ( plain ) ) ( nurl_str_len ( block ) ) }
