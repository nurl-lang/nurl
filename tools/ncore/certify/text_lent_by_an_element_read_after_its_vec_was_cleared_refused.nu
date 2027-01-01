// AGORA-2250: text read out of an element under no name of its own is held to
// the Vec: read after `vec_clear`, no certificate.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Vec String ) words ( vec_new [String] )
    ( vec_push [String] words ( string_from `banana` ) )
    : s w ( string_data ( vec_at [String] words 0 ) )
    ( vec_clear [String] words )
    ^ - ( nurl_str_len w ) 6
}
