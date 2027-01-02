// sink_param_given_away_by_one_arm_and_lent_by_the_other_in_a_generic_struct_refused: …in a generic struct of the program
// Read as a handle over one payload, the struct lent nothing
// map: §7.6 | A2 | rejected | - | AGORA-2263: a generic struct of the program is its fields
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: P [A] { A a H h }

@ put [A] sink A a H h → ( P A ) { ^ @ ( P A ) { a h } }

@ f sink H p i k → ( P i ) { ^ ? > k 0 ( id [( P i )] @ ( P i ) { 3 p } ) ( id [( P i )] ( put [i] 3 p ) ) }

@ main → i {
    : ( P i ) y ( f ( mk 5 ) 0 )
    ( nurl_println_int . . y h n )
    ^ 0
}
