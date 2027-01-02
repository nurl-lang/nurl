// local_of_a_block_read_by_an_inner_block_and_lent_out_by_a_call_refused: a value block binds a value with no copy and ends in an inner block that ends in it; a call hands the block's value on, and the function hands that back
// The value was released at the function's exit and by the caller again (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: what a call lends out of a local does not outlive the function, however deep the block that names it
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ f → H { ^ ( id [H] { : H z ( mk 5 ) { z } } ) }

@ main → i {
    : H y ( f )
    ( nurl_println_int . y n )
    ^ 0
}
