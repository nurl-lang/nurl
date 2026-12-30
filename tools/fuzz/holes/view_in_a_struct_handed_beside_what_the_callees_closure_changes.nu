// map: §2.4 | A2 | rejected | - | the view is in a field of an argument of the same call (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

: S { s w i n }

@ two ( @ i ( Vec String ) ) g S q ( Vec String ) z → i { : i n ( g z ) ( nurl_println . q w ) ^ n }

@ main → i { : ( Vec String ) v ( mv 1 ) : S q @ S { ( string_data ( vec_at [String] v 0 ) ) 1 } ^ ( two \ ( Vec String ) x → i { ( vec_set [String] x 0 ( mk 7 ) ) ^ 0 } q v ) }
