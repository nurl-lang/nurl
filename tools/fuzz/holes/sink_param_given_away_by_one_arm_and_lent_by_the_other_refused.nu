// sink_param_given_away_by_one_arm_and_lent_by_the_other_refused: a sink parameter that one arm of a join hands back in a literal and the other lends by a call
// Given away on one way and kept on the other, the parameter passed for gone; on the second way the function released what it handed back
// map: §7.6 | A2 | rejected | - | AGORA-2263: a parameter kept on one of the ways here is released there, whatever another did
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String s }

% Drop H { @ drop H h → v { = g_gone + g_gone . h n } }

@ mk i n → H { = g_made + g_made n ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

: P { i a H h }

@ put i a H h → P { ^ @ P { a h } }

@ f sink H p i k → P { ^ ? > k 0 ( id [P] @ P { 3 p } ) ( id [P] ( put 3 p ) ) }

@ main → i {
    : P y ( f ( mk 5 ) 0 )
    ( nurl_println_int . . y h n )
    ^ 0
}
