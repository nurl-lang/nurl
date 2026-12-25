// value_with_no_copy_lent_on_by_the_next_call_given_to_a_sink_is_refused: `: H b ( same ( either a c ) )  ( keep [H] b )`, a type with a `% Drop`: on the calls that hand `a` back it is `a`'s value, and there is no copy to give away.
// Closed (AGORA-1842): a result that lends such a value on stays a lend for what takes it (eng_apply_call_do).
// A first form of that rule accepted it: the destructor of `a` ran twice.
// map: §7.6 | A2 | rejected | - | a borrowed value that cannot be copied is not given away
$ `stdlib/core/vec.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ either H x b c → H { ? c { ^ x } {} ^ @ H { 5 } }

@ same H x → H { ^ x }

@ keep [A] A x → i { : ( Vec A ) v ( vec_new [A] ) ( vec_push [A] v x ) ^ ( vec_len [A] v ) }

@ main → i {
    : H a @ H { 1 }
    : H b ( same ( either a T ) )
    ( nurl_println_int ( keep [H] b ) )
    ^ . a n
}
