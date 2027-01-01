// temporary_taken_over_in_a_literal_handed_on_by_a_call_runs_clean: a temporary given to a function that puts it into a literal beside a value of its own, or into an enum's box, and hands that on through a call
// The function takes the argument over, so the result lends nothing of it; the check of temporaries asked only what the call lends on, and refused the program (AGORA-2039)
// map: §7.6 | A2 | runs-clean | - | AGORA-2039: a parameter the function takes over is not lent by its result
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + * g_gone 10 . h n } }

: N { i n }

% Drop N { @ drop N h → v { = g_gone + * g_gone 10 . h n } }

: B2 { H f H g }

: C2 { N f N g }

: | E { Yes H No }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ mkn i n → N { ^ @ N { n } }

@ hand B2 x → B2 { ^ x }

@ handn C2 x → C2 { ^ x }

@ hande E x → E { ^ x }

@ f H a → B2 { ^ ( hand @ B2 { a ( mk 2 ) } ) }

@ fn N a → C2 { ^ ( handn @ C2 { a ( mkn 2 ) } ) }

@ fe H a → E { ^ ( hande @ E { Yes a } ) }

@ use sink B2 x → i { ^ + . . x f n . . x g n }

@ usen sink C2 x → i { ^ + . . x f n . . x g n }

@ usee sink E x → i { ^ ?? x { Yes h → . h n No → 0 } }

// What was used, and which destructors have run by now, in order of no matter.
@ said s what i got i want i gone → v {
    ? & == got want | == g_gone gone == g_gone + * % gone 10 10 / gone 10 {} {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) )
    }
    = g_gone 0
}

@ main → i {
    ( said `a struct of two` ( use ( f ( mk 1 ) ) ) 3 12 )
    ( said `a struct of two numbers` ( usen ( fn ( mkn 1 ) ) ) 3 12 )
    ( said `an enum's box` ( usee ( fe ( mk 1 ) ) ) 1 1 )
    : B2 b ( f ( mk 1 ) )
    ( said `bound: nothing is gone yet` . . b f n 1 0 )
    ^ 0
}
