// slice_a_defer_loop_parked_and_a_later_panic_run_its_destructors_twice_runs_clean: a loop with a `;` binds a slice of values with a destructor every round; the function panics after it, under `recover`. Each destructor runs once.
// Closed: a slice an earlier round left is the parked list's when it goes onto it, and its registration by its buffer ends there (__dkpark_emit). Guard of AGORA-1799: the list was registered in every round, so that it came first by accident; registered once, it came second.
// map: §7.2 | B | runs-clean | - | AGORA-1799 guard: a slice parked by a defer loop is released by the list alone when a panic unwinds the frame
$ `stdlib/std/panic.nu`

: C { i n }

: ~ i g_made 0

: ~ i g_gone 0

% Drop C { @ drop C c → v { = g_gone + g_gone 1 } }

@ mk i n → C {
    = g_made + g_made 1
    ^ @ C { n }
}

@ f i rounds → v {
    : ~ i j 0
    ~ < j rounds {
        : [C xs [C | ( mk j ) ( mk + j 10 )]
        ; {}
        = j + j 1
    }
    ( panic `stop` )
}

@ main → i {
    : ~ i r 0
    ~ < r 5 {
        : i k r
        ?? ( recover \ → v { ( f k ) } ) { T _ → {} F e → {} }
        ? != g_made g_gone { ( nurl_eprint `probe check failed: a destructor ran twice or never\n` ) ^ 1 } {}
        = r + r 1
    }
    ^ 0
}
