// map: §2.11 | A2 | rejected | - | a view of the argument the callee ran the closure on first: only the last was followed (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ both ( @ i ( Vec String ) ) g ( Vec String ) v ( Vec String ) z → i { : i n ( g v ) ^ + n ( g z ) }

@ main → i { : ( Vec String ) v ( mv 1 ) : ( Vec String ) z ( mv 2 ) : s q ( string_data ( vec_at [String] v 0 ) ) : i r ( both \ ( Vec String ) x → i { ( vec_set [String] x 0 ( mk 7 ) ) ^ 0 } v z ) ( nurl_println q ) ^ r }
