// local_of_a_block_in_a_block_chosen_by_an_arm_and_lent_out_by_a_call_refused: a block's name for what a block in it made, chosen by the arms of a `?`, and handed back by what a call lends
// The function released the value, and its caller had it
// map: §7.6 | A2 | rejected | - | AGORA-2274: what a call lends out of a local of the function does not leave it
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n String s }

% Drop H { @ drop H h → v {} }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

@ f i k → H { ^ ( id [H] { : H z { : H y ( mk 4 ) y } ? > k 1 z z } ) }

@ main → i {
    : H y ( f 2 )
    ( nurl_println_int . y n )
    ^ 0
}
