// (AGORA-2267) The same text read after the change: on the calls that lent it,
// it is gone. Must be refused.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ name_of Names m i k → s {
    ? > k 9 { ^ ( nurl_str_int k ) } {}
    ^ ( string_data ( vec_at [String] . m v k ) )
}

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . m v ( string_from `n` ) )
    : s t ( name_of m 0 )
    ( vec_clear [String] . m v )
    ^ ( nurl_str_len t )
}
