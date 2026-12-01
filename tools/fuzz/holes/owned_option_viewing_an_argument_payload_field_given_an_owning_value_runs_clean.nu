// owned_option_viewing_an_argument_payload_field_given_an_owning_value_runs_clean: AGORA-850 guard — `?? ( wrap t ) { T e → { = . e name ( string_from … ) … } … }` where `wrap` hands back an option of its own whose payload views `t`
// The call hands its result over (its summary's res is `own`), so the arm owns the payload: an owning store into it is the arm's and is released with it. A payload that views an argument is no lent payload (CodeRabbit on github#2514).
// map: §2.10 | A2 | runs-clean | - | AGORA-850 guard: the payload of an option a call hands over, viewing an argument, given an owning value in its arm
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`

: App { String name i n }
: V { s v String name }

@ wrap s t → ?V { ^ @ ?V { T @ V { t ( string_from `fresh, long enough for a heap buffer` ) } } }

@ main → i {
    : s t `a view`
    ?? ( wrap t ) { T e → { = . e name ( string_from `new, long enough for a heap buffer` ) ( nurl_println ( string_data . e name ) ) } F → {} }
    ^ 0
}
