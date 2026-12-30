// map: §2.4 | A2 | rejected | - | the closure called here, no callee between (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ main → i { : ( Vec String ) v ( mv 1 ) : ( @ i ( Vec String ) ( Vec String ) ) g \ ( Vec String ) a ( Vec String ) b → i { : s w ( string_data ( vec_at [String] a 0 ) ) ( vec_set [String] b 0 ( mk 7 ) ) ( nurl_println w ) ^ 0 } ^ ( g v v ) }
