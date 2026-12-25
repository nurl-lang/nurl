// mem_dup_of_a_fresh_s_binding_returned_runs_clean: `^ ( mem_dup a )`, a an `s` given a fresh string: the copy is a second name of a's buffer, which leaves with it (agora #478, AGORA-1757).
// map: §2.10 | A2 | runs-clean | - | agora #478: `^ ( mem_dup a )`, a an `s` given a fresh string
$ `stdlib/core/string.nu`

@ label → s {
    : s a ( nurl_str_cat `a fresh string, ` `long enough for a heap buffer` )
    ^ ( mem_dup a )
}

@ main → i { ( nurl_println ( label ) ) ^ 0 }
