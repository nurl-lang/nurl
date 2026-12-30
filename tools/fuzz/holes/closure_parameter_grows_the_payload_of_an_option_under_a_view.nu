// map: §2.11 | A2 | rejected | - | the payload is grown in place (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ outer ( @ v ? String ) g ? String v → v { ?? v { T x → { : s w ( string_data x ) ( g v ) ( nurl_println w ) } F → {} } }

@ main → i { : ?String s @ ?String { T ( mk 1 ) } ( outer \ ? String o → v { ?? o { T x → { ( string_push_str x `more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more` ) } F → {} } } s ) ^ 0 }
