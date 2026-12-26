// second_name_of_what_a_call_lends_through_an_arm_pushed_refused: `: ~ ?H w k  ( vec_push [?H] v w )`, `k` what `( id ? c a ( mk 2 ) )` lends where `c` holds. `( vec_push [?H] v k )` was refused.
// Closed: a second name of what a call lends on some runs is that lend.
// Beside AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a second name of an option with no copy that a call lends on some runs, pushed: released twice
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

@ id ? H x → ?H { ^ x }

@ f b c → i {
    : ?H a ( mo 1 )
    : ?H k ( id ? c a ( mo 2 ) )
    : ~ ? H w k
    : ( Vec ? H ) v ( vec_new [? H] )
    ( vec_push [? H] v w )
    ^ ( vec_len [? H] v )
}

@ main → i { ^ - + ( f T ) ( f F ) 2 }
