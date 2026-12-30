// map: §2.4 | A2 | rejected | - | the function between knows no body; its caller does (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ two ( @ i ( Vec String ) ) g ( Vec String ) v ( Vec String ) z → i { : s w ( string_data ( vec_at [String] v 0 ) ) : i n ( g z ) ( nurl_println w ) ^ n }

@ mid ( @ i ( Vec String ) ) g ( Vec String ) v → i { ^ ( two g v v ) }

@ main → i { : ( Vec String ) v ( mv 1 ) ^ ( mid \ ( Vec String ) x → i { ( vec_set [String] x 0 ( mk 7 ) ) ^ 0 } v ) }
