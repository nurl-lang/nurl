// forwarded_owned_option_payload_field_given_an_owning_value_runs_clean: AGORA-850 guard — `?? ( id ( wrap t ) ) { T e → { = . e name ( string_from … ) … } … }`, `id` handing its option parameter back whole
// The option is the caller's own on this run (nurlc answers the forwarder per call), so the arm owns the payload and an owning store into it is released with it. The lent decision follows the temporary's ownership, not the callee's summary (CodeRabbit on github#2514).
// map: §2.10 | A2 | runs-clean | - | AGORA-850 guard: the payload of an owned option handed back whole by a forwarder, given an owning value in its arm
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: App { String name i n }
: V { s v String name }

@ wrap s t → ?V { ^ @ ?V { T @ V { t ( string_from `fresh, long enough for a heap buffer` ) } } }

@ id ? V o → ?V { ^ o }

@ main → i {
    : s t `a view`
    ?? ( id ( wrap t ) ) { T e → { = . e name ( string_from `new, long enough for a heap buffer` ) ( nurl_println ( string_data . e name ) ) } F → {} }
    ^ 0
}
