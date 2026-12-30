// changeable_name_of_a_value_with_nothing_to_tell_it_by_given_away_runs_clean: AGORA-2049 — a `: ~` name of a value whose type has a `% Drop` and owns no memory, `: ~ N b a : N z ? c b o ( eat z )`: whose value the name held was told by comparing addresses, and there was none. The value was given away and released by its owner as well, or by nobody. Destructor run twice.
// map: §7.6 | B | runs-clean | - | AGORA-2049: a value of a type with no copy and no memory of its own is told from another by all of its parts, and of two owners of equal ones one gives way
$ `stdlib/core/vec.nu`

: ~ i g_made 0

: ~ i g_gone 0

: N { i n }

% Drop N { @ drop N h → v { = g_gone + g_gone . h n } }

@ mk i n → N { = g_made + g_made n ^ @ N { n } }

@ eat sink N x → i { ^ . x n }

@ by_a_join b c N a N o → i { : ~ N b a : N z ? c b o ^ ( eat z ) }

@ beside_itself b c N a N o → i { : ~ N b a ? c { = b o } {} : N z ? c b b ^ ( eat z ) }

@ of_another_name b c sink N a sink N o → i { : ~ N d a ? c { = d o } {} : ~ N b d ^ ( eat b ) }

@ pushed b c N a N o → i { : ~ N d a ? c { = d o } {} : ~ N b d : ( Vec N ) v ( vec_new [N] ) ( vec_push [N] v b ) ^ . ( vec_at [N] v 0 ) n }

@ one_of_its_own b c N a → i { : ~ N b a ? c { = b ( mk 5 ) } {} : N z ? c b b ^ ( eat z ) }

// (Two owners of equal values: one of them gives way.)
@ of_two_equal_ones b c N a N o → i { : ~ N b a = b o : N z ? c b a ^ ( eat z ) }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ all b c → i {
    : ~ i r 0
    = r + r ( by_a_join c ( mk 1 ) ( mk 2 ) )
    = r + r ( beside_itself c ( mk 10 ) ( mk 20 ) )
    = r + r ( of_another_name c ( mk 100 ) ( mk 200 ) )
    = r + r ( pushed c ( mk 1000 ) ( mk 2000 ) )
    = r + r ( one_of_its_own c ( mk 7 ) )
    = r + r ( of_two_equal_ones c ( mk 3 ) ( mk 3 ) )
    ^ r
}

@ main → i { ( report ( all T ) 2229 ) ( report ( all F ) 1122 ) ^ 0 }
