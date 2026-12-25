// raw_string_second_name_handed_back_as_it_is_runs_clean: `: s o ( mk x )  : s r o  ^ r`, o an owned raw string or one owned on some runs; r a name, a block's value, a join's, a function's that hands its argument back; by `^`, off the end, out of a field, past a `;` block that reads o
// map: §1 | A2 | runs-clean | - | AGORA-1757: the owner's string leaves with the value, whatever it is called
$ `stdlib/core/string.nu`

: P { s a i n }

@ mks s x → s { ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( mks x ) }

@ same s x → s { ^ x }

@ by_name s x → s { : s o ( mks x ) : s r o ^ r }

@ off_the_end s x i k → s { : s o ( mix x k ) : s r { : i z 1 o } r }

@ of_a_call s x i k → s { : s o ( mix x k ) : s r ( same o ) : s q ( mks x ) ^ ? > k 5 q r }

@ of_a_field s x → s { : s o ( mks x ) : P p @ P { o 1 } ^ . p a }

@ past_a_defer s x i k → s { : s o ( mks x ) : s r o ; { ? > ( nurl_str_len o ) 1000 { ( nurl_print o ) } {} } ^ ? > k 5 `1` r }

@ total i k → i {
    : ~ i n ( nurl_str_len ( by_name `a` ) )
    = n + n ( nurl_str_len ( off_the_end `a` k ) )
    = n + n ( nurl_str_len ( of_a_call `a` k ) )
    = n + n ( nurl_str_len ( of_a_field `a` ) )
    ^ + n ( nurl_str_len ( past_a_defer `a` k ) )
}

@ main → i {
    ? | != ( total 0 ) 155 != ( total 1 ) 95 { ( nurl_eprintln `probe check failed: another string than the one named` ) ^ 1 } {}
    ^ 0
}
