// temporary_handed_back_whole_through_a_literal_and_a_call_runs_clean: a temporary whose type has a destructor and no copy, given to a function that hands it back through calls, a literal, an option, a name, a block or an arm
// A value of numbers had its destructor run for the temporary and again for the result, or before the result was read (AGORA-2220); then, and for a type with memory always, the program was refused, since every lend that is handed on was taken for one of a part (AGORA-2239)
// map: §7.6 | A2 | runs-clean | - | AGORA-2220, AGORA-2239: what a call hands on whole is the temporary, and goes on with the result
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_gone 0

: N { i n }

% Drop N { @ drop N h → v { = g_gone + * g_gone 10 . h n } }

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + * g_gone 10 . h n } }

: B { N f }

: C { H f }

: D { B b i k }

@ mkn i n → N { ^ @ N { n } }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ hand [A] A x → A { ^ x }

@ handb B x → B { ^ x }

@ handc C x → C { ^ x }

@ plain N a → N { ^ ( hand [N] a ) }

@ lit N a → B { ^ ( handb @ B { a } ) }

@ twice N a → B { ^ ( handb ( handb @ B { a } ) ) }

@ named N a → B { : B z ( handb @ B { a } ) ^ z }

@ arm N a → B { ^ ? > . a n 5 ( handb @ B { a } ) @ B { a } }

@ either N a → B { ? > . a n 5 { ^ ( handb @ B { a } ) } { ^ @ B { a } } }

@ or_new N a → B { ? > . a n 5 { ^ ( handb @ B { ( mkn 8 ) } ) } {} ^ ( handb @ B { a } ) }

@ inner N a → D { ^ ( hand [D] @ D { @ B { a } 3 } ) }

@ opt N a → ?N { ^ ( hand [? N] @ ?N { T a } ) }

@ text H a → C { ^ ( handc @ C { a } ) }

// Each says what had gone when it was read: nothing may.
@ rd B x → i { ^ + * 100 g_gone . . x f n }

@ use sink B x → i { ^ + * 100 g_gone . . x f n }

@ usec sink C x → i { ^ + * 100 g_gone . . x f n }

@ used sink D x → i { ^ + * 100 g_gone . . . x b f n }

@ rdo ? N x → i { ^ ?? x { T h → + * 100 g_gone . h n F → 0 } }

@ rdn N x → i { ^ + * 100 g_gone . x n }

// The value read, and whose destructors ran by now, in order.
@ said s what i got i want i gone → v {
    ? & == got want == g_gone gone {} { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) }
    = g_gone 0
}

@ main → i {
    ( said `through a call alone` ( rdn ( plain ( mkn 1 ) ) ) 1 1 )
    ( said `a literal, taken` ( use ( lit ( mkn 1 ) ) ) 1 1 )
    ( said `a literal, read` ( rd ( lit ( mkn 1 ) ) ) 1 1 )
    ( said `two calls` ( use ( twice ( mkn 1 ) ) ) 1 1 )
    ( said `a name` ( use ( named ( mkn 1 ) ) ) 1 1 )
    ( said `an arm` + ( use ( arm ( mkn 1 ) ) ) ( rd ( arm ( mkn 7 ) ) ) 108 17 )
    ( said `either way` + ( use ( either ( mkn 1 ) ) ) ( rd ( either ( mkn 7 ) ) ) 108 17 )
    ( said `or a new one: lent` ( use ( or_new ( mkn 1 ) ) ) 1 1 )
    ( said `or a new one: its own` ( use ( or_new ( mkn 7 ) ) ) 708 78 )
    ( said `a literal in a literal` ( used ( inner ( mkn 1 ) ) ) 1 1 )
    ( said `an option` ( rdo ( opt ( mkn 1 ) ) ) 1 1 )
    ( said `with memory` ( usec ( text ( mk 1 ) ) ) 1 1 )
    : B y ( lit ( mkn 1 ) )
    ( said `bound: nothing is gone` ( rd y ) 1 0 )
    ^ 0
}
