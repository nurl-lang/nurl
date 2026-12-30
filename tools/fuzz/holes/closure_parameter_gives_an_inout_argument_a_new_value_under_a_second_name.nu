// map: §2.11 | A2 | rejected | - | the closure takes it inout: the whole value may be another (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ outer ( @ v inout String ) g inout String v → v { : String q v ( g v ) ( nurl_println ( string_data q ) ) }

@ main → i { : ~ String s ( mk 1 ) ( outer \ inout String x → v { = x ( mk 7 ) } s ) ^ 0 }
