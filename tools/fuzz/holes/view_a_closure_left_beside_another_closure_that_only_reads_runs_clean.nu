// Another closure the callee runs, which only reads the one container, ends no view that the first left of it (AGORA-1936).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ two ( @ v ( Vec String ) ( Vec s ) ) f ( @ i ( Vec String ) ) g ( Vec String ) v ( Vec s ) out → i {
    ( f v out )
    : i n ( g v )
    ( nurl_println ( vec_at [s] out 0 ) )
    ^ n
}

@ main → i { : ( Vec String ) v ( one )
    : ~ ( Vec s ) o ( vec_new [s] )
    : i n ( two \ ( Vec String ) x ( Vec s ) w → v { ( vec_push [s] w ( string_data ( vec_at [String] x 0 ) ) ) } \ ( Vec String ) x → i { ^ ( vec_len [String] x ) } v o )
    ( nurl_println_int n ) ^ 0 }
