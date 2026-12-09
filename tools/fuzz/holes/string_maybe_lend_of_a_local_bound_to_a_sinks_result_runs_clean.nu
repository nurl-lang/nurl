// string_maybe_lend_of_a_local_bound_to_a_sinks_result_runs_clean: AGORA-869 — `: String x ( maybe o k )`, the local o's value on one run and a fresh String on another, handed to a `sink` whose result is bound (`: i r ( eat x ) ^ r`) rather than handed back at once
// The binding's lent bit copies x for the `sink` on the run maybe lent, so eat releases the copy and o its own. The engine refused this as a borrow handed to a `sink` (AGORA-1118's rule, withdrawn); ASan and LeakSanitizer report nothing.
// map: §7.2 | A2 | runs-clean | - | a maybe-lend of a local handed to a `sink`, its result bound before the return
$ `stdlib/core/string.nu`

@ maybe String a i k → String { ? == k 0 { ^ a } {} ^ ( string_from `a fresh value long enough for the heap here` ) }

@ eat sink String s → i { ^ ( string_len s ) }

@ run i k → i {
    : String o ( string_from `a local value long enough for the heap` )
    : String x ( maybe o k )
    : i r ( eat x )
    ^ + r ( string_len o )
}

@ main → i {
    ( nurl_println_int + ( run 0 ) ( run 1 ) )
    ^ 0
}
