// argument_handed_back_through_a_binding_runs_clean: a callee that may hand its argument back as is, given an owned local; its result bound and handed back. On the run where the result is the local, the local's string leaves with it (AGORA-1757).
// map: CallT.summary | A1 | runs-clean | h117 | callee may return its arg; result of owned local bound and returned
$ `stdlib/core/string.nu`

@ clone_or_lend s v i flag → s {
    ? == flag 1 { ^ ( nurl_str_cat v `` ) } {}
    ^ v
}

@ dup_it s a i flag → s {
    : s v ( nurl_str_cat a `x` )
    : s r ( clone_or_lend v flag )
    ^ r
}

@ main → i {
    : s q ( dup_it `cd` 0 )
    ( nurl_print q ) ( nurl_print `\n` )
    ^ 0
}
