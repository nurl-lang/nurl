// parameter_a_join_or_a_block_lends_to_an_inner_name_given_another_runs_clean: a
// `: ~` name of an inner block holds a parameter's value on some runs, an arm's or
// what a call in a block handed back, and is given another: the parameter is read
// after.
// map: §2.2, §7.6 | A2 | runs-clean | - | the join took a `sink` parameter for good: use after free, in v0.105.0 too (AGORA-1835)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | G { Full H Bare i }

@ mkg i n → G { ^ @ G { Full ( mk n ) } }

@ seeg G x → i { ^ ?? x { Full h → ( see h ) Bare n → n } }

@ pick b c G x → G { ? c { ^ x } {} ^ ( mkg 5 ) }

@ out_of_a_join sink H a b c → i {
    : ~ i r 0
    ? > ( nurl_argc ) 0 {
        : ~ H z ? c a ( mk 2 )
        = r ( see z )
        = z ( mk 7 )
        = r + * 10 r ( see z )
    } {}
    ^ + * 10 r ( see a )
}

@ in_every_round sink H a b c → i {
    : ~ i r 0
    : ~ i k 0
    ~ < k 2 {
        = k + k 1
        : ~ H z ? c a ( mk 2 )
        = r + + * 10 r ( see z ) ( see a )
    }
    ^ r
}

@ handed_on_by_the_name sink H a b c → H { : ~ H z ? c a ( mk 2 ) ^ z }

@ given_away_by_the_name sink H a b c → i { : ~ H z ? c a ( mk 2 ) ^ ( eat z ) }

@ handed_back_by_a_block sink H a b c → H { ^ { ? c a ( mk 2 ) } }

@ out_of_a_blocks_call G a b c → i {
    : ~ i r 0
    ? > ( nurl_argc ) 0 {
        : ~ G z ( mkg 7 )
        = z { ( pick c a ) }
        = r ( seeg z )
        = z ( mkg 8 )
        = r + * 10 r ( seeg z )
    } {}
    ^ + * 10 r ( seeg a )
}

@ main → i {
    ( check == ( out_of_a_join ( mk 1 ) T ) 171 `a join, the parameter` )
    ( check == ( out_of_a_join ( mk 1 ) F ) 271 `a join, the other` )
    ( check == ( in_every_round ( mk 1 ) T ) 22 `a loop, the parameter` )
    ( check == ( in_every_round ( mk 1 ) F ) 33 `a loop, the other` )
    ( check == ( see ( handed_on_by_the_name ( mk 1 ) T ) ) 1 `handed on, the parameter` )
    ( check == ( see ( handed_on_by_the_name ( mk 1 ) F ) ) 2 `handed on, the other` )
    ( check == ( given_away_by_the_name ( mk 1 ) T ) 1 `given away, the parameter` )
    ( check == ( given_away_by_the_name ( mk 1 ) F ) 2 `given away, the other` )
    ( check == ( see ( handed_back_by_a_block ( mk 1 ) T ) ) 1 `a block, the parameter` )
    ( check == ( see ( handed_back_by_a_block ( mk 1 ) F ) ) 2 `a block, the other` )
    {
        : G p ( mkg 1 )
        ( check == ( out_of_a_blocks_call p T ) 181 `a block's call, the parameter` )
        ( check == ( out_of_a_blocks_call p F ) 581 `a block's call, a fresh one` )
        ( check == ( seeg p ) 1 `the caller's own` )
    }
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
