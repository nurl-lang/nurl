// field_of_a_call_that_answers_per_run_handed_back_runs_clean: `^ . ( mkp c d ) s`, mkp handing back d or a value of its own: so does this function
// main ec5b67431: the fresh one leaked at every caller.
// map: §7.6 | A2 | runs-clean | - | AGORA-1837: a field of a per-run result handed back
$ `stdlib/core/string.nu`

: B { String s i k }

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( mk ) 3 } }

@ pick b c String x String y → String { ? c { ^ x } {} ^ y }

@ id String x → String { ^ x }

@ mkp b c B d → B { ? c { ^ @ B { ( mk ) 1 } } {} ^ d }

@ rp b c B d → String { ^ . ( mkp c d ) s }

@ main → i {
    : B d ( mkb )
    : String u ( rp T d )
    : String v ( rp F d )
    ( nurl_println_int + + ( string_len u ) ( string_len v ) ( string_len . d s ) )
    ^ 0
}
