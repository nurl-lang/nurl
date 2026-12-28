// Run twice, the closure changes one field and leaves a view of the other: they are two values (AGORA-1936).
// map: §2.4 | A2 | runs-clean | - | an effect through a view the argument holds is one on what it views

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ one → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 1 ) ) ^ v }

: P { ( Vec String ) a ( Vec String ) b }

@ h ( @ v ( Vec String ) ( Vec String ) ( Vec s ) ) f ( Vec String ) a ( Vec String ) b ( Vec s ) out → v { ( f a b out ) ( nurl_println ( vec_at [s] out 0 ) ) ( f a b out ) ( nurl_println ( vec_at [s] out 0 ) ) }

@ main → i { : P p @ P { ( one ) ( one ) } : ( Vec s ) o ( vec_new [s] ) ( h \ ( Vec String ) x ( Vec String ) y ( Vec s ) o → v { ( vec_set [String] x 0 ( mk 7 ) ) ( vec_push [s] o ( string_data ( vec_at [String] y 0 ) ) ) } . p a . p b o ) ^ 0 }
