// param_or_what_a_call_makes_on_some_runs_in_a_literal_refused: a literal handed back holds a parameter, or what a call hands back that lends the parameter on some runs and makes a new value on the others
// The literal answered "lent" on every run, so on the runs that made a new value no one released it (AGORA-2268)
// map: §7.6 | A2 | rejected | - | AGORA-2268: a value is owned or lent, and the function's answer says which
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ pick i c H a → H { ? > c 0 { ^ a } {} ^ ( mk 9 ) }

@ f i c H a → B { ^ @ B { ? > c 1 a ( pick c a ) } }

@ main → i {
    : B y ( f 0 ( mk 5 ) )
    ( nurl_println_int . . y f n )
    ^ 0
}
