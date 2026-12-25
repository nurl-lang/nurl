// 'v' has no value, so no binding, parameter or field holds one: refused
// where it is written, and in an instance of a generic, which names the type
// argument and the call (AGORA-1766).
: Bx [A] { A x }

@ apply [R] ( @ R i ) f → R {
    : R r ( f 1 )
    ^ r
}

@ takes v x → i { ^ 0 }

@ binds ( @ v i ) g → v { : v r ( g 1 ) }

@ opt → ?v { ^ @ ?v { F } }

@ sl → v { : [v z [v |] }
@ inst → v { : ( Bx v ) b @ ( Bx v ) {} }

@ main → i {
    ( apply [v] \ i x → v { ( nurl_println_int x ) } )
    ^ 0
}
