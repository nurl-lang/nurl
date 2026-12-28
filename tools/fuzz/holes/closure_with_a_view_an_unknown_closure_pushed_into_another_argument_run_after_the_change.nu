// What the closure keeps in its other argument is a closure, and that one captured
// the view: a closure's type does not say so (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ go ( @ v ( Vec String ) ( Vec ( @ v ) ) ) f → v {
    : ( Vec String ) v ( one )
    : ( Vec ( @ v ) ) o ( vec_new [( @ v )] )
    ( f v o )
    ( vec_set [String] v 0 ( mk 5 ) )
    : ( @ v ) g ( vec_at [( @ v )] o 0 )
    ( g )
}

@ main → i {
    ( go \ ( Vec String ) x ( Vec ( @ v ) ) o → v {
        : s t ( string_data ( vec_at [String] x 0 ) )
        ( vec_push [( @ v )] o \ → v { ( nurl_print t ) } )
    } )
    ^ 0
}
