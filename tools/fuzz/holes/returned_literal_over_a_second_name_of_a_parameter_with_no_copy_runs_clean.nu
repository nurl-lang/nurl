// returned_literal_over_a_second_name_of_a_parameter_with_no_copy_runs_clean: AGORA-1720 — a returned literal over a second name of a parameter with no copy, `: H b a ^ @ E { Yes b }`, and an option or a result over the parameter itself, `^ @ ?H { T a }`: refused, though a struct over either was not. The literal is what it is over the parameter: a lend of it, or, in a variant's box, its owner.
// map: §7.6 | B | runs-clean | - | AGORA-1720: in a returned literal a second name of a parameter is the parameter, whatever the literal: a struct, an option, a result, a variant or one in another
$ `stdlib/core/string.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → H { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ H { n t } }

: B { H f i k }

: O { B b i k }

: | E { No Yes H }

@ struct b c H a → B { : H b a ? c { ^ @ B { b 1 } } {} ^ @ B { ( mk 4 ) 1 } }

@ option b c H a → ?H { ? c { ^ @ ?H { T a } } {} ^ @ ?H { T ( mk 4 ) } }

@ option_name b c H a → ?H { : H b a ? c { ^ @ ?H { T b } } {} ^ @ ?H { T ( mk 4 ) } }

@ failure b c H a → !i H { : H b a : H d b ? c { ^ @ !i H { F d } } {} ^ @ !i H { T 4 } }

@ variant b c H a → E { : H b a ? c { ^ @ E { Yes b } } {} ^ @ E { Yes ( mk 4 ) } }

@ nested b c H a → O { : H b { a } ^ ? c @ O { @ B { b 1 } 2 } @ O { @ B { ( mk 4 ) 1 } 2 } }

@ opt ? H o → i { ^ ?? o { T h → . h n F → -1 } }

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ both b c → i {
    : H p ( mk 1 )
    : ~ i r 0
    { : B z ( struct c p ) = r + r . . z f n }
    { : ?H z ( option c p ) = r + r ( opt z ) }
    { : ?H z ( option_name c p ) = r + r ( opt z ) }
    { : !i H z ( failure c p ) = r + r ?? z { T k → k F h → . h n } }
    { : O z ( nested c p ) = r + r . . . z b f n }
    = r + r . p n
    { : E z ( variant c p ) = r + r ?? z { Yes h → . h n No → -1 } }
    ^ r
}

@ main → i {
    ( report ( both T ) 7 )
    ( report ( both F ) 25 )
    ^ 0
}
