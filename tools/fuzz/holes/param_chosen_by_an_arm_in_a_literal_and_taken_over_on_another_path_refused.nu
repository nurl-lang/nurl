// param_chosen_by_an_arm_in_a_literal_and_taken_over_on_another_path_refused: a literal handed back holds a parameter that an arm chose, and the function gives the parameter to a `sink` on another path
// The caller had given the value up, and the function released it on the way out with the literal still holding it: read and released again by the caller (AGORA-2268)
// map: §7.6 | A2 | rejected | - | AGORA-2268: a parameter the function takes over on one path is its own on all
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ eat sink H a → i { ^ . a n }

@ id [A] A x → A { ^ x }

@ f i c H a → B {
    ? > c 2 { : i z ( eat a ) ^ @ B { ( mk z ) } } {}
    ^ @ B { ? > c 1 a ( id [H] a ) }
}

@ main → i {
    : B y ( f 0 ( mk 5 ) )
    ( nurl_println_int . . y f n )
    ^ 0
}
