// A closure whose body the function does not know pushes a view of one argument
// into the other; both are locals of the function, which gives the element a new
// value and reads the view (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ go ( @ v ( Vec String ) ( Vec s ) ) f → v {
    : ( Vec String ) v ( one )
    : ( Vec s ) o ( vec_new [s] )
    ( f v o )
    ( vec_set [String] v 0 ( mk 5 ) )
    ( nurl_print ( vec_at [s] o 0 ) )
}

@ main → i { ( go \ ( Vec String ) x ( Vec s ) o → v { ( vec_push [s] o ( string_data ( vec_at [String] x 0 ) ) ) } ) ^ 0 }
