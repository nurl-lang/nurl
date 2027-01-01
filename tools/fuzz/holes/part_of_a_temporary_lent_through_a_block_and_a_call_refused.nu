// part_of_a_temporary_lent_through_a_block_and_a_call_refused: a function hands back a field of its parameter through a value block and a call; the argument is a temporary that owns more
// The summary took the block for one that lends nothing, and the rest of the temporary was released by nobody (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a part of a temporary is refused whatever the callee put it through
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: C { H f H g }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ f C a → H { ^ ( id [H] { : i k 3 . a f } ) }

@ main → i {
    : H y ( f @ C { ( mk 5 ) ( mk 6 ) } )
    ( nurl_println_int . y n )
    ^ 0
}
