// option_literal_around_a_call_given_a_join_of_second_names_runs_clean: `: String b a  : String u o  ^ @ ?String { T ( pick c ? c b u ) }`: the function lends `a` and `o` back, and a caller's temporaries given for them live as long as the result
// main a089adc5d: the function told no caller that it lends them: the temporary was released and the result read after it.
// map: §2.4 | B | runs-clean | - | AGORA-1838: what a returned option literal lends through a call that was given a join of second names of parameters
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk 5 ) }

@ len ? String o → i { ^ ?? o { T s → ( string_len s ) F → 0 } }

@ f b c String a String o → ?String {
    : String b a
    : String u o
    ^ @ ?String { T ( pick c ? c b u ) }
}

@ g b c String a → ?String { : String b a ^ @ ?String { T ( pick c b ) } }

@ run b c → i { : ?String r ( f c ( mk 1 ) ( mk 2 ) ) ^ + ( len r ) ( len ( g c ( mk 3 ) ) ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( run T ) ( run F ) 124 `the values read` )
    ^ 0
}
