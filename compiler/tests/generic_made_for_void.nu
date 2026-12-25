// A generic function whose result type is made 'v' hands on what gives no
// value (AGORA-1766 refuses only one that would hold it).
$ `stdlib/core/io.nu`

@ call [R] ( @ R i ) f → R { ^ ( f 1 ) }

@ pick [R] b c ( @ R i ) f → R { ^ ? c { ( f 2 ) } { ( f 3 ) } }

@ wrap [R] ( @ R i ) f → i { : ( @ R ) h \ → R { ^ ( f 4 ) } ( h ) ^ 0 }

@ res [E] ( @ !v E ) f → i { ?? ( f ) { T x → { ^ 5 } F e → { ^ 6 } } }

: Avoid { i voided }

@ main → i {
    ( call [v] \ i x → v { ( nurl_println_int x ) } )
    ( pick [v] F \ i x → v { ( nurl_println_int x ) } )
    ( nurl_println_int ( wrap [v] \ i x → v { ( nurl_println_int x ) } ) )
    ( nurl_println_int ( res [i] \ → !v i { ^ @ !v i { T 0 } } ) )
    : Avoid a @ Avoid { 7 }
    ( nurl_println_int . a voided )
    ^ 0
}
