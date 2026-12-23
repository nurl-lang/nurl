// option_payload_with_a_copy_read_by_position_and_pushed_runs_clean: AGORA-1465: `: ~ ??String q …  : ?String a . q 1  ( vec_push [?String] y a )`, then the same with a result handed on by a closure
// The push takes a copy, and `q` keeps its own: a compiler that took the payload for one with no copy let `q` go too, and it leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1465: a payload that has a copy, read by position and handed on, leaves its option as it was
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk → ?String { ^ @ ?String { T ( string_from `a text long enough for the heap` ) } }

@ mkr → !String i { ^ @ !String i { T ( string_from `a text long enough for the heap` ) } }

@ eat sink ! String i h → i { ^ ?? h { T s → ( string_len s ) F e → e } }

@ pushed → i {
    : ~ ?? String q @ ?? String { T ( mk ) }
    : ?String a . q 1
    : ( Vec ? String ) y ( vec_new [? String] )
    ( vec_push [? String] y a )
    ^ ?? ( vec_get [? String] y 0 ) { T o → ?? o { T s → ( string_len s ) F → 0 } F → 0 }
}

@ captured → i {
    : ~ ? ! String i q @ ?!String i { T ( mkr ) }
    : !String i a . q 1
    : !String i z a
    : ( @ i ) g \ → i { ^ ( eat z ) }
    : i r ( g )
    : !String i w . q 1
    ^ + r ?? w { T s → ( string_len s ) F e → e }
}

@ main → i { ( nurl_println_int ( pushed ) ) ( nurl_println_int ( captured ) ) ^ 0 }
