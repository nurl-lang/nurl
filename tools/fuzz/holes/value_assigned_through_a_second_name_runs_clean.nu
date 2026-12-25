// value_assigned_through_a_second_name_runs_clean: `= v a`, `a` a `: ~`
// name of `o`'s value that an `=` gave its own on some runs. What `a` holds moves
// into `v`: its own there, `o`'s on the others. Told by no address where the value
// is a struct of numbers.
// map: §2.2, §7.6 | A2 | runs-clean | - | codegen let `v` borrow where the engine moved: a destructor that never ran, and a closure given `v` stopped (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: N { i n }

% Drop N { @ drop sink N x → v { = g_live - g_live . x n } }

@ num i n → N { = g_live + g_live n ^ @ N { n } }

@ eat_num sink N x → i { ^ . x n }

@ sunk b c → i {
    : ~ N o ( num 1 )
    : ~ N a o
    ? c { = a ( num 2 ) } {}
    : ~ N v ( num 9 )
    = v a
    ^ ( eat_num v )
}

@ handed_back b c → N {
    : ~ N o ( num 1 )
    : ~ N a o
    ? c { = a ( num 2 ) } {}
    : ~ N v ( num 9 )
    = v a
    ^ v
}

@ given_again b c → i {
    : ~ H o ( mk 1 )
    : ~ H a o
    ? c { = a ( mk 2 ) } {}
    : ~ H v ( mk 9 )
    = v a
    = a ( mk 3 )
    ^ + * 10 ( see v ) ( see a )
}

@ through_a_closure → i {
    : ~ N o ( num 1 )
    : ~ N a o
    : ~ N v ( num 9 )
    = v a
    : N z v
    : ( @ i ) g \ → i { ^ ( eat_num z ) }
    ^ ( g )
}

@ main → i {
    ( check == ( sunk T ) 2 `a sink, its own` )
    ( check == ( sunk F ) 1 `a sink, the other's` )
    { : N r ( handed_back T ) ( check == . r n 2 `handed back, its own` ) }
    { : N r ( handed_back F ) ( check == . r n 1 `handed back, the other's` ) }
    ( check == ( given_again T ) 23 `given another, its own` )
    ( check == ( given_again F ) 13 `given another, the other's` )
    ( check == ( through_a_closure ) 1 `a closure that gives it away` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
