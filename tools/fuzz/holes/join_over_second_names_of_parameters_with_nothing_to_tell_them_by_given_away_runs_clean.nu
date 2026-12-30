// join_over_second_names_of_parameters_with_nothing_to_tell_them_by_given_away_runs_clean: AGORA-2005 — a join over second names of parameters whose type has a `% Drop` and owns nothing, `: N b { a } : N z ? c b o ( eat z )`: which parameter the value was, was told by comparing it, and there was nothing to compare. The parameter was given away and released as well. Destructor run twice.
// map: §7.6 | B | runs-clean | - | AGORA-2005: an arm that ends in a second name of a parameter hands on that parameter
: ~ i g_made 0

: ~ i g_gone 0

: N { i n }

% Drop N { @ drop N h → v { = g_gone + g_gone . h n } }

@ mk i n → N { = g_made + g_made n ^ @ N { n } }

@ eat sink N x → i { ^ . x n }

@ in_a_call b c N a N o → i { : N b a : N u o : N z ? c b u ^ ( eat z ) }

@ of_a_block b c N a N o → i { : N b { a } : N z ? c { b } { o } ^ ( eat z ) }

@ beside_itself b c N a N o → i { : N b a : N z ? c b a ^ ( eat z ) }

@ in_a_closure b c N a N o → i { : N b a : N d b : N z ?? c { T → d F → o } : ( @ i ) g \ → i { ^ ( eat z ) } ^ ( g ) }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ all b c → i {
    : ~ i r 0
    = r + r ( in_a_call c ( mk 1 ) ( mk 2 ) )
    = r + r ( of_a_block c ( mk 10 ) ( mk 20 ) )
    = r + r ( beside_itself c ( mk 100 ) ( mk 200 ) )
    = r + r ( in_a_closure c ( mk 1000 ) ( mk 2000 ) )
    ^ r
}

@ main → i { ( report ( all T ) 1111 ) ( report ( all F ) 2122 ) ^ 0 }
