// temporary_rc_shared_into_the_result_of_a_call_refused: a temporary Rc given to a function that puts a share of it into a literal beside a value with no copy, and hands the literal back through a call
// The Rc was released by no one where the call was accepted
// map: §7.6 | A2 | rejected | - | AGORA-2263: a temporary goes on with the result, or is released after the call
$ `stdlib/core/io.nu`
$ `stdlib/std/rc.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: R { ( Rc H ) b H h }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ put ( Rc H ) b H h → R { ^ ( id [R] @ R { b h } ) }

@ main → i {
    : R y ( put ( rc_new [H] ( mk 4 ) ) ( mk 5 ) )
    ( nurl_println_int . . y h n )
    ^ 0
}
