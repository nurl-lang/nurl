// value_lent_through_an_arm_of_an_argument_put_into_a_literal_refused: `: ?H k ( id ? c a ( mk 2 ) )  : B y @ B { k 1 }`. Where `c` holds, `k` is `a`'s value: `y` released it, and then `a` did.
// Closed: an option that an arm of the argument lent is not told apart by its buffer, as one of a local named in the call is, and no literal takes it.
// AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | an option with no copy that a call lends through an arm of its argument, put into a literal: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: B { ? H f i z }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ id ? H x → ?H { ^ x }

@ read B x → i { ^ ?? . x f { T h → ( string_len . h t ) F → 0 } }

@ f b c → i {
    : ?H a ( mk 1 )
    : ?H k ( id ? c a ( mk 2 ) )
    : B y @ B { k 1 }
    ^ ( read y )
}

@ main → i { ^ - + ( f T ) ( f F ) 62 }
