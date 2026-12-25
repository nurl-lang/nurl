// An inner Vec handed back out of a parameter is the caller's own, whatever
// name the outer one was read under: a push through it is seen in the outer
// one. Under a name, an option literal around it held a copy (AGORA-1803).
$ `stdlib/core/vec.nu`

: Store { ( Vec ( Vec i ) ) rows i n }

@ by_field Store h → ( Vec i ) { ^ ( vec_at [( Vec i )] . h rows 0 ) }

@ by_name Store h → ( Vec i ) { : ( Vec ( Vec i ) ) r . h rows ^ ( vec_at [( Vec i )] r 0 ) }

@ by_get Store h → ?( Vec i ) { : ( Vec ( Vec i ) ) r . h rows ^ ( vec_get [( Vec i )] r 0 ) }

@ wrapped_field Store h → ?( Vec i ) { ^ @ ?( Vec i ) { T ( vec_at [( Vec i )] . h rows 0 ) } }

@ wrapped_name Store h → ?( Vec i ) { : ( Vec ( Vec i ) ) r . h rows ^ @ ?( Vec i ) { T ( vec_at [( Vec i )] r 0 ) } }

@ wrapped_pick Store h b c → ?( Vec i ) { : ( Vec ( Vec i ) ) r . h rows ^ @ ?( Vec i ) { T ? c ( vec_at [( Vec i )] r 0 ) ( vec_at [( Vec i )] r 0 ) } }

@ assigned Store h → ?( Vec i ) {
    : ~ ( Vec ( Vec i ) ) r . h rows
    = r . h rows
    : ( Vec i ) e ( vec_at [( Vec i )] r 0 )
    ^ @ ?( Vec i ) { T e }
}

@ assigned_payload Store h → ?( Vec i ) {
    : ~ ( Vec ( Vec i ) ) r . h rows
    = r . h rows
    ?? ( vec_get [( Vec i )] r 0 ) { T x → { ^ @ ?( Vec i ) { T x } } F → {} }
    ^ @ ?( Vec i ) { F }
}

@ add ? ( Vec i ) o → v { ?? o { T x → { ( vec_push [i] x 1 ) } F → {} } }

@ main → i {
    : Store h @ Store { ( vec_new [( Vec i )] ) 1 }
    ( vec_push [( Vec i )] . h rows ( vec_new [i] ) )
    ( vec_push [i] ( by_field h ) 1 )
    ( vec_push [i] ( by_name h ) 1 )
    ( add ( by_get h ) )
    ( add ( wrapped_field h ) )
    ( add ( wrapped_name h ) )
    ( add ( wrapped_pick h T ) )
    ( add ( assigned h ) )
    ( add ( assigned_payload h ) )
    ( nurl_println_int ( vec_len [i] ( vec_at [( Vec i )] . h rows 0 ) ) )
    ^ 0
}
