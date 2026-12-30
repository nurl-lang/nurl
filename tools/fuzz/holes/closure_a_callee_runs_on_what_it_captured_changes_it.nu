// map: §2.11 | A2 | rejected | - | two names for one value inside the body (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ one ( @ i ( Vec String ) ) g ( Vec String ) z → i { ^ ( g z ) }

@ main → i { : ( Vec String ) v ( mv 1 ) ^ ( one \ ( Vec String ) x → i { : s w ( string_data ( vec_at [String] v 0 ) ) ( vec_set [String] x 0 ( mk 7 ) ) ( nurl_println w ) ^ 0 } v ) }
