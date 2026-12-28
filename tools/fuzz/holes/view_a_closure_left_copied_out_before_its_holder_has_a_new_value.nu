// The container a closure left a view in is given a new value, but a clone of it holds the view still (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ go ( @ v ( Vec String ) ( Vec s ) ) f ( Vec String ) v inout ( Vec s ) out → v {
    ( f v out )
    : ( Vec s ) kept ( vec_clone [s] out )
    = out ( vec_new [s] )
    ( vec_set [String] v 0 ( mk 5 ) )
    ( nurl_println ( vec_at [s] kept 0 ) )
}

@ main → i { : ( Vec String ) v ( one )
    : ~ ( Vec s ) o ( vec_new [s] )
    ( go \ ( Vec String ) x ( Vec s ) w → v { ( vec_push [s] w ( string_data ( vec_at [String] x 0 ) ) ) } v o )
    ^ 0 }
