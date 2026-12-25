// second_name_of_a_parameter_with_no_copy_in_a_returned_literal_runs_clean: `: H b a  ^ @ B { b 1 }`: the literal lends what a is, as `@ B { a 1 }` does; a caller's temporary goes with it
// main 490c1de6a: refused, "a borrowed value would have to be copied here".
// map: §7.6 | A2 | runs-clean | - | AGORA-1720: a second name of a parameter is that parameter in a returned literal
$ `stdlib/core/string.nu`

: ~ i g_live 0
: H { i n String t }
: B { H f i k }
: C { B g i k }

% Drop H { @ drop H h → v { = g_live - g_live 1 } }

@ mk i n → H { = g_live + g_live 1 ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ f b c H a → B {
    : H b a
    ? c { ^ @ B { b 1 } } {}
    ^ @ B { ( mk 4 ) 1 }
}

@ g b c H a → ?B {
    : H d a
    : H b d
    ? c { ^ @ ?B { T @ B { b 1 } } } {}
    ^ @ ?B { T @ B { ( mk 4 ) 1 } }
}

@ h H a → C { : H b { a } ^ @ C { @ B { b 1 } 2 } }

@ run b c → i {
    : H p ( mk 1 )
    : B x ( f c p )
    : B y ( f c ( mk 2 ) )
    : ?B z ( g c p )
    : ?B w ( g c ( mk 3 ) )
    : C u ( h p )
    : C v ( h ( mk 5 ) )
    : i zn ?? z { T q → . . q f n F → 0 }
    : i wn ?? w { T q → . . q f n F → 0 }
    ^ + + . . x f n . . y f n + + zn wn + . . . u g f n . . . v g f n
}
// (1 + 2 + 1 + 3 where lent, 4 four times where not; 1 + 5 both times)
@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    : i r + ( run T ) ( run F )
    ( check == r 35 `the values read` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
