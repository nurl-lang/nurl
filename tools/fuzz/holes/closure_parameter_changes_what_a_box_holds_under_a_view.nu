// map: §2.11 | A2 | rejected | - | box_set in the body (AGORA-1981)
$ `stdlib/core/string.nu`
$ `stdlib/core/box.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ outer ( @ v ( Box String ) ) g ( Box String ) v → v { : s w ( string_data ( box_get [String] v ) ) ( g v ) ( nurl_println w ) }

@ main → i { : ( Box String ) b ( box_new [String] ( mk 1 ) ) ( outer \ ( Box String ) x → v { ( box_set [String] x ( mk 7 ) ) } b ) ^ 0 }
