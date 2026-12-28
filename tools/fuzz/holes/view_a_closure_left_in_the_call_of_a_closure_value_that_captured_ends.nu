// The callee is a closure value, each closure captured a number, and the other one ends the view (AGORA-1936).
// map: §2.4 | A2 | rejected | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

@ main → i { : ( Vec String ) v ( one ) : ( Vec s ) o ( vec_new [s] ) : i p ( vec_len [String] v ) : i q + p 1 : i r + q 1
    : ( @ i ( @ v ( Vec String ) ( Vec s ) ) ( @ i ( Vec String ) ) ( Vec String ) ( Vec s ) ) two \ ( @ v ( Vec String ) ( Vec s ) ) f ( @ i ( Vec String ) ) g ( Vec String ) v ( Vec s ) out → i { ( f v out ) : i n ( g v ) ( nurl_println ( vec_at [s] out 0 ) ) ^ + n r }
    : i n ( two \ ( Vec String ) x ( Vec s ) w → v { ( nurl_println_int + p q ) ( vec_push [s] w ( string_data ( vec_at [String] x 0 ) ) ) } \ ( Vec String ) x → i { ( vec_set [String] x 0 ( mk 7 ) ) ^ p } v o ) ( nurl_println_int n ) ^ 0 }
