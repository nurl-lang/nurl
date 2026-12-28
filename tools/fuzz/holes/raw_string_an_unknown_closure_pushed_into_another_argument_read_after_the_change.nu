// The closure is handed the view itself, and keeps it in its other argument
// (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ go ( @ v s ( Vec s ) ) f → v {
    : ( Vec String ) v ( one )
    : ( Vec s ) o ( vec_new [s] )
    ( f ( string_data ( vec_at [String] v 0 ) ) o )
    ( vec_set [String] v 0 ( mk 5 ) )
    ( nurl_print ( vec_at [s] o 0 ) )
}

@ main → i { ( go \ s x ( Vec s ) o → v { ( vec_push [s] o x ) } ) ^ 0 }
