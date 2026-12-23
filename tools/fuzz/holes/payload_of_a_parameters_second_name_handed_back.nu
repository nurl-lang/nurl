// payload_of_a_parameters_second_name_handed_back: `: En b p  ?? b { Has a → { : ( Vec i ) r a  ^ r } … }`, p a parameter of an enum
// The payload is the caller's through every name of it, and goes back lent. Under a name that an `=` gave p's value on one path only, it is the function's own on the other, and a copy goes back.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: guard, a first cut took the second name for an owner and wrote invalid IR
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | En { No Has String }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ same String x → String { ^ x }

@ named En p String fb → String {
    : En b p
    ?? b { Has a → { : String r a ^ r } No → {} }
    ^ fb
}

@ by_a_call En p String fb → String {
    : En b p
    ?? b { Has a → { ^ ( same a ) } No → {} }
    ^ fb
}

@ by_a_join b c En p String fb → String {
    : En b p
    ?? b { Has a → { ^ ? c ( same a ) fb } No → {} }
    ^ fb
}

@ on_one_path b c En p String fb → String {
    : ~ En b @ En { Has ( txt ) }
    ? c { = b p } {}
    ?? b { Has a → { ^ ( same a ) } No → {} }
    ^ fb
}

@ both b c → i {
    : En o @ En { Has ( txt ) }
    : String fb ( txt )
    : ~ i n + ( string_len ( named o fb ) ) ( string_len ( by_a_call o fb ) )
    = n + n + ( string_len ( by_a_join c o fb ) ) ( string_len ( on_one_path c o fb ) )
    ^ + n + ( string_len fb ) ?? o { Has s → ( string_len s ) No → 0 }
}

@ main → i { ( nurl_println_int + ( both T ) ( both F ) ) ^ 0 }
