// raw_string_second_names_of_owned_slots_runs_clean: a `: ~ s` binding given another raw string binding, `: ~ s y x`, and a join with an arm that names one, `: s r ? c rest ( f )`: each holds a copy where the owner owns its string on every run, and goes on past the owner's next value; past a call that says per run whose it is, the owner is left as it was
// map: §7.6 | A2 | runs-clean | - | AGORA-1757: copies of an owned slot, views of one owned on some runs
$ `stdlib/core/string.nu`

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ rows s text i k → i {
    : ~ s rest ( nurl_str_cat text `;last` )
    : ~ i n 0
    ~ != 0 ( nurl_str_len rest ) {
        : i at ( nurl_str_find rest `;` )
        : s row ? < at 0 rest ( nurl_str_slice rest 0 at )
        = rest ? < at 0 `` ( nurl_str_slice rest + at 1 - - ( nurl_str_len rest ) at 1 )
        = n + n ( nurl_str_len row )
    }
    ^ n
}

@ copies s x i k → i {
    : ~ s a ( nurl_str_cat x x )
    : ~ s b a
    = a `short`
    : ~ s c ( mix x k )
    : ~ s d c
    : i n + ( nurl_str_len b ) ( nurl_str_len d )
    = d ( nurl_str_cat x `d` )
    ^ + + n ( nurl_str_len a ) + ( nurl_str_len c ) ( nurl_str_len d )
}

@ main → i {
    ? | | != ( rows `one;three;seven` 0 ) 17 != ( copies `ab` 0 ) 76 != ( copies `ab` 1 ) 16 {
        ( nurl_eprintln `probe check failed: another text than the one bound` )
        ^ 1
    } {}
    ^ 0
}
