// map: §2.11 | A2 | rejected | - | the same, an enum of the program (AGORA-1981)
$ `stdlib/core/string.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

: | En { No Has String }

@ outer ( @ v En ) g En v → v { ?? v { Has x → { : s w ( string_data x ) ( g v ) ( nurl_println w ) } No → {} } }

@ main → i { : En e @ En { Has ( mk 1 ) } ( outer \ En o → v { ?? o { Has x → { ( string_push_str x `more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more and more` ) } No → {} } } e ) ^ 0 }
