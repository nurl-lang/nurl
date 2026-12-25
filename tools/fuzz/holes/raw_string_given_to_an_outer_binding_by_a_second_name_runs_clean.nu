// raw_string_given_to_an_outer_binding_by_a_second_name_runs_clean: `: ~ s r x  { : s t ( mix x )  = r t }`, mix's result the caller's on some runs; t given by itself, by a second name, a block, a join, a call; from an arm, a loop, an inner block
// Closed (AGORA-1500): t releases its string at the end of its block; r gets a copy on the runs what it is given is that string, told by the buffer.
// main b9286bdd8: AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | runs-clean | - | AGORA-1500: a raw string that an outer binding goes on with
$ `stdlib/core/string.nu`

@ mks s x → s { ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( mks x ) }

@ same s x → s { ^ x }

@ by_itself s x i k → i { : ~ s r x { : s t ( mix x k ) = r t } ^ ( nurl_str_len r ) }

@ by_a_name s x i k → i { : ~ s r x { : s t ( mks x ) : s u t : s w u = r w } ^ ( nurl_str_len r ) }

@ by_a_block s x i k → i { : ~ s r x ? < k 9 { : s t ( mks x ) = r { : s u t u } } {} ^ ( nurl_str_len r ) }

@ by_a_join s x i k → i { : ~ s r x { : s t ( mix x k ) = r ? > k 1 x { : s u t u } } ^ ( nurl_str_len r ) }

@ by_a_call s x i k → i { : ~ s r x { : s t ( mix x k ) = r ( same t ) } ^ ( nurl_str_len r ) }

@ in_a_loop s x i k → i {
    : ~ s r x
    : ~ i j 0
    ~ < j 3 { : s t ( mix r k ) { : s u t = r u } = j + j 1 }
    ^ ( nurl_str_len r )
}

@ handed_back s x i k → s { : ~ s r x { : s t ( mix x k ) = r t } ^ ? > k 5 `1` r }

@ total i k → i {
    : ~ i n 0
    = n + n + ( by_itself `a` k ) ( by_a_name `a` k )
    = n + n + ( by_a_block `a` k ) ( by_a_join `a` k )
    = n + n + ( by_a_call `a` k ) ( in_a_loop `a` k )
    ^ + n ( nurl_str_len ( handed_back `a` k ) )
}

@ main → i {
    : s got ( nurl_str_cat3 ( nurl_str_int ( total 0 ) ) ` ` ( nurl_str_int ( total 1 ) ) )
    ? == 0 ( nurl_str_eq got `277 67` ) { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` got ) ) ^ 1 } {}
    ^ 0
}
