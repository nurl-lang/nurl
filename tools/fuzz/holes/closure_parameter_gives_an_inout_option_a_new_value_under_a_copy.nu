// map: §2.11 | A2 | rejected | - | the same, an option (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ outer ( @ v inout ? String ) g inout ? String v → v { : ?String q v ( g v ) ?? q { T x → ( nurl_println ( string_data x ) ) F → {} } }

@ main → i { : ~ ? String s @ ?String { T ( mk 1 ) } ( outer \ inout ? String x → v { = x @ ?String { T ( mk 7 ) } } s ) ^ 0 }
