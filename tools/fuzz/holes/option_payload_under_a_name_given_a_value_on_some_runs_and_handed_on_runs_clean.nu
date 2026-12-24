// option_payload_under_a_name_given_a_value_on_some_runs_and_handed_on_runs_clean: `?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} ( eat y ) } … }`, H with a `% Drop` and no copy: the payload of a local, a `sink` parameter and a result under a `: ~` name that an `=` gives a value of its own on no, some or all runs, handed to a `sink`, a Vec, a literal, a second name and an option
// Guard for AGORA-1508: a part an `=` gave the binding is lent on the runs it was given (refused where it has no copy), and the payload an arm bound it to is not: it goes on by that name, and its option with it.
// map: §7.6 | A1 | runs-clean | - | AGORA-1508: an arm's payload under a `: ~` name, replaced on some runs, then handed on
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i made 0
: ~ i gone 0
: H { String t i n }

% Drop H { @ drop sink H h → v { = gone + gone 1 } }

: L { H h i k }

@ mk i n → H { = made + made 1 ^ @ H { ( string_from `a text long enough for the heap` ) n } }

@ some i n → ?H { ^ @ ?H { T ( mk n ) } }

@ res i n → !H i { ^ @ !H i { T ( mk n ) } }

@ eat sink H h → i { ^ . h n }

@ look H h → i { ^ . h n }

@ loc_some_eat b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} ( eat y ) } F → 0 } }

@ loc_some_push b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v y ) ( vec_len [H] v ) } } F → 0 } }

@ loc_some_lit b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : L q @ L { y 1 } ( look . q h ) } } F → 0 } }

@ loc_some_name b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : H z y ( eat z ) } } F → 0 } }

@ loc_some_opt b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ?H q @ ?H { T y } ?? q { T u → ( look u ) F → 0 } } } F → 0 } }

@ loc_some_two b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ~ H z y ? d { = z ( mk 9 ) } {} ( eat z ) } } F → 0 } }

@ loc_some_late b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { ? d { ( eat y ) } { 0 } } } F → 0 } }

@ loc_both_eat b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } ( eat y ) } F → 0 } }

@ loc_both_push b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v y ) ( vec_len [H] v ) } } F → 0 } }

@ loc_both_lit b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { : L q @ L { y 1 } ( look . q h ) } } F → 0 } }

@ loc_both_name b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { : H z y ( eat z ) } } F → 0 } }

@ loc_both_opt b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { : ?H q @ ?H { T y } ?? q { T u → ( look u ) F → 0 } } } F → 0 } }

@ loc_both_two b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { : ~ H z y ? d { = z ( mk 9 ) } {} ( eat z ) } } F → 0 } }

@ loc_both_late b c b d → i { : ?H o ( some 1 )
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } { = y ( mk 8 ) } { ? d { ( eat y ) } { 0 } } } F → 0 } }

@ snk_some_eat b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} ( eat y ) } F → 0 } }

@ snk_some_push b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v y ) ( vec_len [H] v ) } } F → 0 } }

@ snk_some_lit b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : L q @ L { y 1 } ( look . q h ) } } F → 0 } }

@ snk_some_name b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : H z y ( eat z ) } } F → 0 } }

@ snk_some_opt b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ?H q @ ?H { T y } ?? q { T u → ( look u ) F → 0 } } } F → 0 } }

@ snk_some_two b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { : ~ H z y ? d { = z ( mk 9 ) } {} ( eat z ) } } F → 0 } }

@ snk_some_late b c b d sink ? H o → i {
    ^ ?? o { T x → { : ~ H y x ? c { = y ( mk 7 ) } {} { ? d { ( eat y ) } { 0 } } } F → 0 } }

@ res_nested_eat b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} ( eat y ) } F _ → 0 } }

@ res_nested_push b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v y ) ( vec_len [H] v ) } } F _ → 0 } }

@ res_nested_lit b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { : L q @ L { y 1 } ( look . q h ) } } F _ → 0 } }

@ res_nested_name b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { : H z y ( eat z ) } } F _ → 0 } }

@ res_nested_opt b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { : ?H q @ ?H { T y } ?? q { T u → ( look u ) F → 0 } } } F _ → 0 } }

@ res_nested_two b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { : ~ H z y ? d { = z ( mk 9 ) } {} ( eat z ) } } F _ → 0 } }

@ res_nested_late b c b d → i { : !H i o ( res 1 )
    ^ ?? o { T x → { : ~ H y x ? c { ? d { = y ( mk 7 ) } {} } {} { ? d { ( eat y ) } { 0 } } } F _ → 0 } }

@ main → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k 4 { = n + n ( loc_some_eat != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_push != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_lit != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_name != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_opt != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_two != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_some_late != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_eat != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_push != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_lit != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_name != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_opt != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_two != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( loc_both_late != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_eat != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_push != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_lit != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_name != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_opt != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_two != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( snk_some_late != 0 & k 1 != 0 & k 2 ( some 1 ) ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_eat != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_push != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_lit != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_name != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_opt != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_two != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ~ < k 4 { = n + n ( res_nested_late != 0 & k 1 != 0 & k 2 ) = k + k 1 } = k 0
    ( nurl_println_int n )
    ? != made gone { ( nurl_eprintln `probe check failed: made and gone differ` ) ^ 3 } {}
    ^ 0
}
