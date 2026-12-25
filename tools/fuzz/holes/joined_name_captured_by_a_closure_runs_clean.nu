// joined_name_captured_by_a_closure_runs_clean: a name bound to a join is
// captured by a closure. The closure's body has it from the environment: what an
// arm selected for it is the frame's to know.
// map: §2.2, §7.5 | A2 | runs-clean | - | the body read the flags of the frame that made it: a leak, or IR that LLVM refuses (AGORA-1510)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ take sink String s → i { ^ ( string_len s ) }

@ text → String { ^ ( string_from `a text that is long enough for the heap` ) }

@ given_away b c → i {
    : ~ String a ( text )
    : String z ? c { a } ( text )
    : ( @ i ) g \ → i { ^ ( take z ) }
    : i r ( g )
    = a ( text )
    ^ + r ( string_len a )
}

@ read b c → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : H a . q 1
    : H z ? c a ( mk 2 )
    : ( @ i ) g \ → i { ^ ( see z ) }
    ^ + ( g ) ( g )
}

@ kept b c → ( @ i ) { : H a ( mk 3 ) : H z ? c a ( mk 4 ) ^ \ → i { ^ ( see z ) } }

@ main → i {
    ( check == ( given_away T ) 78 `given away, an owner's` )
    ( check == ( given_away F ) 78 `given away, a fresh one` )
    ( check == ( read T ) 2 `read, a payload` )
    ( check == ( read F ) 4 `read, a fresh one` )
    { : ( @ i ) k ( kept T ) ( check == ( k ) 3 `handed back, an owner's` ) }
    { : ( @ i ) k ( kept F ) ( check == ( k ) 4 `handed back, a fresh one` ) }
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
