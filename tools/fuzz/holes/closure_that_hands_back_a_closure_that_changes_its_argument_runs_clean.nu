// closure_that_hands_back_a_closure_that_changes_its_argument_runs_clean: AGORA-1989 — one over an argument of the call changes the caller's value, not a copy.
// map: §7.5 | A2 | runs-clean | - | AGORA-1989: the closure that a closure hands back owns what it captured
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ mk ( Vec i ) x → ( @ v ) { ^ \ → v { ( vec_push [i] x 9 ) } }

: S { ( @ v ) f }

@ main → i { : ~ ( Vec i ) xs ( vec_new [i] ) : ( @ ( @ v ) ( Vec i ) ) g \ ( Vec i ) p → ( @ v ) { ^ ( mk p ) } : ( @ v ) d ( g xs ) ( d ) ( d ) ? != ( vec_len [i] xs ) 2 { ( nurl_eprintln `probe check failed: a copy was changed` ) } {} ^ 0 }
