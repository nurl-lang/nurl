// closure_that_makes_a_string_given_to_res_map_err_is_refused: an error payload.
// Closed: AGORA-2044, a raw string that a closure makes and a library function stores is owned by nothing.
// main 084933057: accepted; each string leaked.
// map: §2.13 | A2 | rejected | - | AGORA-2044: an error payload
$ `stdlib/core/string.nu`
$ `stdlib/core/result.nu`

@ one s k → i {
    : ~ i t 0
    : !i s q @ !i s { F k } ?? ( res_map_err [i s s] q \ s x → s { ^ ( nurl_str_cat x `cd` ) } ) { T g → {} F e → { = t + t ( nurl_str_len e ) } }
    ^ t
}

@ main → i {
    : ~ i n 0
    : ~ i t 0
    ~ < n 100 { : s k ( nurl_str_cat `ab` ( nurl_str_int n ) ) = t + t ( one k ) = n + n 1 }
    ( nurl_print ( nurl_str_int t ) )
    ^ 0
}
