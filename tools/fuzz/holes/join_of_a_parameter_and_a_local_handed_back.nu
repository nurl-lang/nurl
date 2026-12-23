// join_of_a_parameter_and_a_local_handed_back: `@ g b c String p → String { : String a ( mk ) ^ ? c p a }`
// The result is the caller's on every run: a moves out, and p is copied. The function told its callers it lends p, and neither value was released.
// map: §7.6 | A2 | runs-clean | - | AGORA-1456: a leak
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ either b c String p → String { : String a ( txt ) ^ ? c p a }

@ falls_off b c String p → String { : String a ( txt ) ? c p a }

@ inner b c String p → String { : String a ( txt ) ^ ? c p ? c a p }

@ by_a_match ? i o String p → String { : String a ( txt ) ^ ?? o { T n → p F → a } }

@ lends b c String p String q → String { ^ ? c p q }

@ both b c → i {
    : String p ( txt )
    : ~ i n ( string_len ( either c p ) )
    = n + n ( string_len ( falls_off c p ) )
    = n + n ( string_len ( inner c p ) )
    = n + n ( string_len ( by_a_match ? c @ ?i { T 1 } @ ?i { F } p ) )
    = n + n ( string_len ( lends c p p ) )
    ^ + n ( string_len p )
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
