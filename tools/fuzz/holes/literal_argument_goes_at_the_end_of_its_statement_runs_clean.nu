// literal_argument_goes_at_the_end_of_its_statement_runs_clean: what a literal argument owns is released once, at the end of the statement that the literal is in: of a binding, of a store, of a call whose callee takes over the view
// The drop of a field counts: late, at the end of the scope, or twice would show.
// map: §2.8 | A2 | runs-clean | - | AGORA-2254: what a literal argument owns is released once, at the end of the statement that the literal is in
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Mark { ( Rc ( Vec i ) ) gone }

% Drop Mark { @ drop Mark m → v { ( vec_push [i] ( rc_get [( Vec i )] . m gone ) 1 ) } }

: Box2 { Mark m ( Vec i ) v s title }

@ mark ( Rc ( Vec i ) ) gone → Mark { ^ @ Mark { ( rc_clone [( Vec i )] gone ) } }

@ title Box2 b → s { ^ . b title }

@ over Box2 b → ( @ i ) { ^ \ → i { ^ ( vec_len [i] . b v ) } }

@ eat sink ( @ i ) f → i { ^ ( f ) }

@ three → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ( vec_push [i] v 2 ) ( vec_push [i] v 3 ) ^ v }

@ want ( Rc ( Vec i ) ) gone i n s what → v {
    : i got ( vec_len [i] ( rc_get [( Vec i )] gone ) )
    ? != got n { ( nurl_eprintln ( nurl_str_cat3 `probe check failed: ` what ( nurl_str_cat3 ( nurl_str_int got ) ` released, not ` ( nurl_str_int n ) ) ) ) } {}
}

@ main → i {
    : ( Rc ( Vec i ) ) gone ( rc_new [( Vec i )] ( vec_new [i] ) )
    : ~ s t ( title @ Box2 { ( mark gone ) ( three ) `bound` } )
    ( want gone 1 `a binding: ` )
    = t ( title @ Box2 { ( mark gone ) ( three ) `stored` } )
    ( want gone 2 `a store: ` )
    : i n ( eat ( over @ Box2 { ( mark gone ) ( three ) `eaten` } ) )
    ( want gone 3 `a view that the callee takes over: ` )
    ( title @ Box2 { ( mark gone ) ( three ) `thrown away` } )
    ( want gone 4 `a value thrown away: ` )
    ( nurl_println t )
    ( nurl_println_int n )
    ^ 0
}
