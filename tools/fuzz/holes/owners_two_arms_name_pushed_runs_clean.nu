// owners_two_arms_name_pushed_runs_clean: the same with a push, an owner on each
// arm: `( vec_push [H] v ? c a b )` (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | …and to a callee that keeps it, whichever arm runs
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : ( Vec H ) v ( vec_new [H] ) : H a ( mkh 1 ) : H b ( mkh 2 ) ( vec_push [H] v ? c a b ) ^ ( vec_len [H] v ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
