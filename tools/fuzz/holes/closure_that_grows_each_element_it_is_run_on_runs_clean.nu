// map: §2.4 | A2 | runs-clean | - | an element at a time, nothing else reaches it (AGORA-1980)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a string made for number ` ( nurl_str_int k ) ) ) }

@ mv i k → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk k ) ) ^ v }

@ each ( @ i String ) g ( Vec String ) v → i { : ~ i k 0 ~ < k ( vec_len [String] v ) { ( g ( vec_at [String] v k ) ) = k + k 1 } ^ 0 }

@ main → i { : ( Vec String ) v ( mv 1 ) ^ ( each \ String x → i { ( string_push_str x `!` ) ^ 0 } v ) }
