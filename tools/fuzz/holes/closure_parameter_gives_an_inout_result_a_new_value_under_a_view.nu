// map: §2.11 | A2 | rejected | - | the same, a result (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ outer ( @ v inout ! String String ) g inout ! String String v → v { ?? v { T x → { : s w ( string_data x ) ( g v ) ( nurl_println w ) } F e → {} } }

@ main → i { : ~ ! String String s @ !String String { T ( mk 1 ) } ( outer \ inout ! String String x → v { = x @ !String String { T ( mk 7 ) } } s ) ^ 0 }
