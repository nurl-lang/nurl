// second_name_of_what_a_call_may_have_lent_given_away: `: T b ( pick c a ) : T x b  ( eat x )`, pick handing a back on some calls and a fresh value on others
// Whose value x holds is told by the value: b's own goes with it, and a's never does, since a borrowed one is copied for the callee. a's flag went down whatever x held, for an option in every case and for any type a callee keeps: its value leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: a leak
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mk → ?String { ^ @ ?String { T ( txt ) } }

@ pick b c ? String x → ?String { ? c { ^ x } {} ^ ( mk ) }

@ picks b c String x → String { ? c { ^ x } {} ^ ( txt ) }

@ eat sink ? String x → v {}

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ an_option b c → i {
    : ?String a ( mk )
    : ?String b ( pick c a )
    : ?String x b
    ( eat x )
    ^ ( len a )
}

@ in_an_option b c → i {
    : ?? String a @ ?? String { T ( mk ) }
    : ( Vec ?? String ) v ( vec_new [?? String] )
    : ?? String x a
    ( vec_push [?? String] v x )
    ? c { ^ 1 } {}
    ^ ( vec_len [?? String] v )
}

@ kept b c → i {
    : String a ( txt )
    : String b ( picks c a )
    : String x b
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v x )
    ^ + ( string_len a ) ( vec_len [String] v )
}

@ main → i {
    ( nurl_println_int + ( an_option T ) ( an_option F ) )
    ( nurl_println_int + ( in_an_option T ) ( in_an_option F ) )
    ( nurl_println_int + ( kept T ) ( kept F ) )
    ^ 0
}
