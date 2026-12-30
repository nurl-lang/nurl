// map: §2.4 | A2 | runs-clean | - | each run is on two values, though either is each argument once (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ both ( @ i ( Vec String ) ( Vec String ) ) g ( Vec String ) a ( Vec String ) b → i { : i n ( g a b ) ^ + n ( g b a ) }

@ main → i { : ( Vec String ) a ( mv 1 ) : ( Vec String ) b ( mv 2 ) ^ ( both \ ( Vec String ) x ( Vec String ) y → i { ( vec_push [String] x ( mem_dup ( vec_at [String] y 0 ) ) ) ^ 0 } a b ) }
