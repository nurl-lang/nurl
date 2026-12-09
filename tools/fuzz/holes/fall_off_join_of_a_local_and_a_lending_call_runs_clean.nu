// fall_off_join_of_a_local_and_a_lending_call_runs_clean: AGORA-869 — `^ ? c l ( id x )`, the local l on one arm and what `id` lends of the parameter x on the other: l moves out with the return, the call's lend is the caller's
// The engine kept l's loan on the join because a join with a call's lend on an arm selected no owner at all; it now selects the ones the join names itself.
// map: §2.2 | A2 | runs-clean | - | a join of a local and a call lending a parameter, handed back
$ `stdlib/core/string.nu`

: D { String s }

% Drop D { @ drop D d → v { ( nurl_println `drop` ) } }

@ mk → D { ^ @ D { ( string_from `a string long enough for a heap buffer ok` ) } }

@ id D d → D { ^ d }

@ g D x b c → D { : D l ( mk ) ^ ? c l ( id x ) }

@ main → i { : D x ( mk ) : D r ( g x T ) : D q ( g x F ) ( nurl_println_int + + ( string_len . r s ) ( string_len . q s ) ( string_len . x s ) ) ^ 0 }
