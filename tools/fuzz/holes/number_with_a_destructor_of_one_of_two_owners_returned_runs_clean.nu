// number_with_a_destructor_of_one_of_two_owners_returned_runs_clean: a value
// with a destructor and nothing in it to tell it by, under a name given one
// of two owners' by `=`: the arm that ran says which owner gives it up. Both
// did, and a destructor never ran (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | the arm that ran says which owner it was
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: N { i n }

// (One decimal place for each value: 111 when all three went once.)
: ~ i g_gone 0

% Drop N { @ drop sink N x → v { = g_gone + g_gone ? == . x n 1 1 ? == . x n 2 10 100 } }

: B { N f i k }

@ f b c → B { : ~ N a @ N { 1 } : ~ N o @ N { 2 } : ~ N v @ N { 3 } = v ? c a o ^ @ B { v 1 } }

@ one b c i want → v {
    = g_gone 0
    { : B z ( f c ) ? == . . z f n want {} { ( nurl_eprintln `probe check failed: the other value` ) } }
    ? == g_gone 111 {} { ( nurl_eprintln `probe check failed: a destructor did not run once` ) }
}

@ main → i { ( one T 1 ) ( one F 2 ) ^ 0 }
