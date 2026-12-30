// second_name_of_a_parameter_with_no_copy_the_function_takes_over_runs_clean: AGORA-2005 — `: H b a`, a second name of an `in` parameter with no copy, in a function that takes the parameter over, `: H b a ^ @ E { Yes a }`: the name had taken the ownership flag from the parameter, and released on the way out what the function handed back. Use after free, and a destructor run twice.
// map: §7.6 | B | runs-clean | - | AGORA-2005: a second name of a parameter its function only borrows is a cursor over it: the parameter keeps the ownership flag, and what the function takes over it takes from there
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → H { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ H { n t } }

: | E { No Yes H }

: | EB { Nob Yesb B i }

: B { H f i k }

: B2 { H f H g }

@ named H a → E { : H b a ^ @ E { Yes a } }

@ read H a → E { { : H b a ( nurl_println_int . b n ) } ^ @ E { Yes a } }

@ in_a_loop H a → B2 { : ~ i k 0 ~ < k 2 { : H b a = k + k . b n } ^ @ B2 { a ( mk k ) } }

@ either_name b c H a → B2 { : H b a : H d b ? c { ^ @ B2 { d ( mk 9 ) } } {} ^ @ B2 { a ( mk 8 ) } }

// (A join that names it in either arm is a name of it too: the block the variant keeps
// it in was released by no one.)
@ of_a_join b c H a → EB { : H b ? c a a ? c { ^ @ EB { Yesb @ B { b 1 } 2 } } {} ^ @ EB { Yesb @ B { ( mk 4 ) 1 } 2 } }

@ get E e → i { ^ ?? e { Yes h → . h n No → -1 } }

@ getb EB e → i { ^ ?? e { Yesb b k → + . . b f n k Nob → -1 } }

@ sum B2 z → i { ^ + . . z f n . . z g n }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i {
    ( report ( get ( named ( mk 1 ) ) ) 1 )
    : ~ i got 0
    { : H p ( mk 2 ) : E z ( read p ) = got ( get z ) }
    ( report got 2 )
    ( report ( sum ( in_a_loop ( mk 3 ) ) ) 6 )
    ( report ( sum ( either_name T ( mk 5 ) ) ) 14 )
    ( report ( sum ( either_name F ( mk 6 ) ) ) 14 )
    ( report ( getb ( of_a_join T ( mk 7 ) ) ) 9 )
    ( report ( getb ( of_a_join F ( mk 7 ) ) ) 6 )
    ^ 0
}
