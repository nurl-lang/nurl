// payload_of_a_temporary_a_returned_literals_block_names_runs_clean: `^ @ B { { a } 1 }`,
// `a` the payload of an enum a match keeps for itself: taken out of there, as
// `^ @ B { a 1 }` takes it. An option or a result of a value with no copy, too.
// map: §2.2, §7.6 | A2 | runs-clean | - | the enum released what the literal held (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | E { V ! i H W i }

: B { ! i H f i k }

@ mkr i n → !i H { ^ @ !i H { F ( mk n ) } }

@ mke i n → E { ^ @ E { V ( mkr n ) } }

@ seer ! i H x → i { ^ ?? x { T q → q F e → ( see e ) } }

@ by_name → B { ?? ( mke 1 ) { V a → { ^ @ B { a 1 } } W a → { ^ @ B { ( mkr 4 ) 1 } } } }

@ by_a_block → B { ?? ( mke 2 ) { V a → { ^ @ B { { a } 1 } } W a → { ^ @ B { ( mkr 4 ) 1 } } } }

@ main → i {
    { : B r ( by_name ) ( check == ( seer . r f ) 1 `its name` ) }
    { : B r ( by_a_block ) ( check == ( seer . r f ) 2 `a block` ) }
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
