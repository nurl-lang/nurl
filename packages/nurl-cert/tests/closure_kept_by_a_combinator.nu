// A combinator hands back a closure that keeps the closure it was handed
// (nurlc copies it, `nurl_closure_clone`): the caller's temporary may end
// before the combinator's result does.
@ twice ( @ i i ) f → ( @ i i ) {
    ^ \ i x → i { ^ ( f ( f x ) ) }
}

@ main → i {
    : ( @ i i ) g ( twice \ i x → i { ^ + x 1 } )
    ^ ( g 1 )
}
