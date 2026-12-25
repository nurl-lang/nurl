// name_of_a_join_in_an_inner_block_given_on_through_a_block_or_an_arm_runs_clean: `{ : H
// b ? c a d ( eat { b } ) }`, a and d of the block outside: the one that the arm named gives
// its value up, as at `( eat b )`.
// map: §2.2 | A2 | runs-clean | - | released twice; refused before a `sink` took a block or a join (AGORA-1518)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ keep [A] A x → i { : ( Vec A ) v ( vec_new [A] ) ( vec_push [A] v x ) ^ ( vec_len [A] v ) }

@ by_name b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( eat b ) } }

@ by_a_block b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( eat { b } ) } }

@ by_an_arm b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( eat ? c b ( mk 2 ) ) } }

@ by_a_block_in_an_arm b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( eat ? c { { b } } { b } ) } }

@ block_to_a_generic b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( keep [H] { b } ) } }

@ arm_to_a_generic b c → i { : H a ( mk 1 ) : H d ( mk 4 ) { : H b ? c a d ^ ( keep [H] ? c b ( mk 2 ) ) } }

@ on_some_runs b c → i {
    : H a ( mk 1 )
    : H d ( mk 4 )
    : ~ i r 0
    { : H b ? c a d ? c { = r ( eat { b } ) } {} }
    ^ r
}

@ main → i {
    ( check == + ( by_name T ) ( by_name F ) 5 `by its name` )
    ( check == g_live 0 `by its name, once each` )
    ( check == + ( by_a_block T ) ( by_a_block F ) 5 `by a block` )
    ( check == g_live 0 `by a block, once each` )
    ( check == + ( by_an_arm T ) ( by_an_arm F ) 3 `by an arm` )
    ( check == g_live 0 `by an arm, once each` )
    ( check == + ( by_a_block_in_an_arm T ) ( by_a_block_in_an_arm F ) 5 `by a block in an arm` )
    ( check == g_live 0 `by a block in an arm, once each` )
    ( check == + ( block_to_a_generic T ) ( block_to_a_generic F ) 2 `a block to a generic` )
    ( check == g_live 0 `a block to a generic, once each` )
    ( check == + ( arm_to_a_generic T ) ( arm_to_a_generic F ) 2 `an arm to a generic` )
    ( check == g_live 0 `an arm to a generic, once each` )
    ( check == + ( on_some_runs T ) ( on_some_runs F ) 1 `on some runs` )
    ( check == g_live 0 `on some runs, once each` )
    ^ 0
}
