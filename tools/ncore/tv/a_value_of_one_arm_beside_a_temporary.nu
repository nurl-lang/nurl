// (AGORA-2177) `picked`'s drop flag is joined with its value, and `mk`'s result is a temporary that the
// core IR never moves.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ found s x → ?String { ^ ? == 0 ( nurl_str_len x ) @ ?String { F } @ ?String { T ( string_from x ) } }

@ mk i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ v
}

@ look ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ eat sink ( Vec i ) v → i { ^ ( vec_len [i] v ) }

@ picked s x i n → i {
    : String v ?? ( found x ) { T a → a F → ( string_from `none` ) }
    ^ + ( string_len v ) ( look ( mk n ) )
}

@ main → i {
    ( nurl_println_int ( picked `ab` 1 ) )
    ( nurl_println_int + ( picked `` 1 ) ( eat ( mk 2 ) ) )
    ^ 0
}
