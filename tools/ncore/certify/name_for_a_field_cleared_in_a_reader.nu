// AGORA-2252: a field's Vec cleared through a name for it, where the function's
// parameter is one it reads: nurlc accepts it and the term has no such change, so
// the function is assumed, never refused.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Config { String name ( Vec i ) xs i n }

@ grow ( Vec i ) v → v { ( vec_push [i] v 1 ) }

@ f Config c → i {
    : ( Vec i ) l . c xs
    ( vec_clear [i] l )
    ^ ( vec_len [i] l )
}

@ main → i {
    : Config c @ Config { ( string_from `m` ) ( vec_new [i] ) 1 }
    ^ ? > ( f c ) 100 1 0
}
