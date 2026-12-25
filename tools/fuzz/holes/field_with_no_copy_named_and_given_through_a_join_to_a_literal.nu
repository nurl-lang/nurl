// field_with_no_copy_named_and_given_through_a_join_to_a_literal: `: H b . p h  : B z @ B { ? c b ( mk 2 ) 1 }`, H with a `% Drop`: b is p's field, and the literal would own it too. Handed back or bound, the join lends it; a literal, a push, a store and a `sink` take it over, and that is refused.
// map: §7.6 | A2 | rejected | - | AGORA-1577: what is lifted for a return is not lifted for who takes the value over
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H h i k }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ f b c B p → v {
    : H b . p h
    : B z @ B { ? c b ( mk 2 ) 1 }
    ( nurl_println_int . . z h n )
}

@ main → i {
    : B x @ B { ( mk 1 ) 1 }
    ( f T x )
    ( f F x )
    ^ 0
}
