// (AGORA-2267) Raw text that is the function's own on one path, a literal on
// another and a parameter's on a third: who releases it is asked of each call.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names { ( Vec String ) v i n }

@ name_of Names m i k → s {
    ? > k 9 { ^ ( nurl_str_int k ) } {}
    ? < k 0 { ^ `none` } {}
    ^ ( string_data ( vec_at [String] . m v k ) )
}

@ handed_on Names m i k → s { ^ ( name_of m k ) }

@ or_as_given s x i k → s { ? > k 3 { ^ ( nurl_str_cat x `!` ) } {} ^ x }

@ main → i {
    : Names m @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . m v ( string_from `n` ) )
    : i n + + ( nurl_str_len ( name_of m 0 ) ) ( nurl_str_len ( handed_on m 12 ) ) ( nurl_str_len ( or_as_given `ab` 0 ) )
    : String kept ( string_from ( name_of m 0 ) )
    ( vec_clear [String] . m v )
    ^ - + n ( string_len kept ) 6
}
