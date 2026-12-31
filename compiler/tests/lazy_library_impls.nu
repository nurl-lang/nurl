// Test: an impl of a library is compiled where its type is reached, and that is by
// more than the program's own words: an empty impl takes the trait's defaults, and
// what those use; a type may be called `__Hidden`; a value may come from a function
// whose result nobody names; and an enum that nobody uses asks for nothing.
$ `compiler/tests/deps/lazy_impls.nu`

: Mine { i a }

% Barks Mine {}

@ say s what i x → v { ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println_int x ) }

@ main → i {
    ( say `a default that makes an object` ( bark @ Mine { 1 } ) )
    ( say `a default with a Vec of what is dropped` ( howl @ Mine { 1 } ) )
    : %Named o ( dyn Named @ __Hidden { 1 } )
    ( say `an object of a type with a private name` ( num o ) )
    ( say `…and its default` ( twice o ) )
    : ( Vec __Hidden ) v ( vec_new [__Hidden] )
    ( vec_push [__Hidden] v @ __Hidden { 2 } )
    ( say `a Vec of them` ( vec_len [__Hidden] v ) )
    ( say `of a type that is not named here` ( num ( quiet 3 ) ) )
    ( say `…through a bound` ( numbers [Quiet] ( quiet 4 ) ( quiet 5 ) ) )
    ^ 0
}
