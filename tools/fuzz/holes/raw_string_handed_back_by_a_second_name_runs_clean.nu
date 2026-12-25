// raw_string_handed_back_by_a_second_name_runs_clean: ``: s k ( mix x )  ^ ? c `1` k``, mix's result the caller's on some runs, and an owned string under a second name; the name bound by itself, by a block, a join, a call; handed back by `^`, off the end, by a closure, past a `;`, from a loop; a `sink` parameter so named (AGORA-1771)
// Closed (AGORA-1500): the exit compares what it hands back with each raw string it releases: the one with that buffer is the caller's, and the return says so.
// main b9286bdd8: AddressSanitizer: heap-use-after-free, LeakSanitizer.
// map: §1 | A2 | runs-clean | - | AGORA-1500: a raw string handed back under a second name
$ `stdlib/core/string.nu`

@ mks s x → s { ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( mks x ) }

@ same s x → s { ^ x }

@ look s x → v { ? > ( nurl_str_len x ) 1000 { ( nurl_print x ) } {} }

@ by_name s x i k → s { : s k1 ( mix x k ) : s r k1 ^ ? > k 5 `1` r }

@ owned s x i k → s { : s o ( mks x ) : s r { : i z 1 o } ^ ? > k 5 `1` r }

@ by_join s x i k → s { : s o ( mix x k ) : s r ? > k 1 o x ^ ?? k { 0 → r 1 → o _ → `two` } }

@ by_call s x i k → s { : s o ( mix x k ) : s r ( same o ) ^ ( mix r k ) }

@ falls_off s x i k → s { : s o ( mix x k ) ? > k 5 `1` o }

@ past_a_defer s x i k → s { : s o ( mix x k ) ; { ( look x ) } : s r o ^ ? > k 5 `1` r }

@ from_a_loop s x i k → s {
    : ~ i j 0
    ~ < j 3 { : s t ( mix x k ) ? > j k { ^ ? > k 5 `1` t } {} = j + j 1 }
    ^ x
}

// The block's own string is no part of what this hands back.
@ literal s x i k → s { ^ { : s t ( mix x k ) ( look t ) `lit` } }

@ sunk sink s x → s { : s r x ^ r }

@ by_closure s x i k → i {
    : ( @ s s ) f \ s y → s { : s o ( mix y k ) : s r o ? > k 5 `1` r }
    ^ ( nurl_str_len ( f x ) )
}

@ total i k → i {
    : ~ i n 0
    = n + n ( nurl_str_len ( by_name `a` k ) )
    = n + n ( nurl_str_len ( owned `a` k ) )
    = n + n ( nurl_str_len ( by_join `a` k ) )
    = n + n ( nurl_str_len ( by_call `a` k ) )
    = n + n ( nurl_str_len ( falls_off `a` k ) )
    = n + n ( nurl_str_len ( past_a_defer `a` k ) )
    = n + n ( nurl_str_len ( from_a_loop `a` k ) )
    = n + n ( nurl_str_len ( literal `a` k ) )
    = n + n ( nurl_str_len ( sunk `a` ) )
    ^ + n ( by_closure `a` k )
}

@ main → i {
    : s got ( nurl_str_cat4 ( nurl_str_int ( total 0 ) ) ` ` ( nurl_str_int ( total 1 ) ) ( nurl_str_cat ` ` ( nurl_str_int ( total 6 ) ) ) )
    ? == 0 ( nurl_str_eq got `252 42 14` ) { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` got ) ) ^ 1 } {}
    ^ 0
}
