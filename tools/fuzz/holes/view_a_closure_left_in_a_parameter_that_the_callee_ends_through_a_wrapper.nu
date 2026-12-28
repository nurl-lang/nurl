// Both containers are the caller's, and so is the closure: the function that ends
// the view says so, through the one between, and the call that hands them the
// closure is refused (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ go ( @ v ( Vec String ) ( Vec s ) ) f ( Vec String ) v ( Vec s ) o → v {
    ( f v o )
    ( vec_set [String] v 0 ( mk 5 ) )
    ( nurl_print ( vec_at [s] o 0 ) )
}

@ mid ( @ v ( Vec String ) ( Vec s ) ) g ( Vec String ) v ( Vec s ) o → v { ( go g v o ) }

@ main → i {
    : ( Vec String ) v ( one )
    : ( Vec s ) o ( vec_new [s] )
    ( mid \ ( Vec String ) x ( Vec s ) o → v { ( vec_push [s] o ( string_data ( vec_at [String] x 0 ) ) ) } v o )
    ^ 0
}
