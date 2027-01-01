// (AGORA-2267) Raw text out of a parameter, at once, by a name, or through
// another function: a view of what the caller holds.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ at Names m i k → s { ^ ( string_data ( vec_at [String] . m v k ) ) }

@ inner Names m i k → s {
    ? < k 0 { ^ `none` } {}
    : s t ( at m k )
    ^ t
}

@ outer Names m i k → s { ^ ( inner m k ) }

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . m v ( string_from `n` ) )
    ^ - ( nurl_str_len ( outer m 0 ) ) 1
}
