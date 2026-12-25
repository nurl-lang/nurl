// second_name_of_a_joins_mutable_name_given_another_value_runs_clean: `: ~ E vv ? c a b  = z vv  = z ( mk 8 )`, E with a `% Drop`: `z` ends with the owners and is one more second name, so `a` keeps its value and may be read after.
// …and `a` given another value instead, `z` read after; and `z` pushed, which takes the value of the one the arm named.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1783
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i made 0

: ~ i gone 0

: E { String s i id }

% Drop E { @ drop E x → v { = gone + gone + 1 * 0 ( string_len . x s ) } }

@ mk i n → E {
    = made + made 1
    ^ @ E { ( string_from `a text long enough for the heap` ) n }
}

@ look E x → i { ^ + . x id * 0 ( string_len . x s ) }

@ is i a i b → v { ? != a b { ( nurl_eprintln `probe check failed: a wrong value` ) } {} }

@ reset b c → v {
    : ~ E a ( mk 1 )
    : E b ( mk 2 )
    : ~ E vv ? c a b
    : ~ E z ( mk 7 )
    = z vv
    ( is ( look z ) ? c 1 2 )
    = z ( mk 8 )
    ( is ( look a ) 1 )
    ( is ( look z ) 8 )
}

@ owner_reset b c → v {
    : ~ E a ( mk 1 )
    : E b ( mk 2 )
    : ~ E vv ( mk 9 )
    = vv ? c a b
    : ~ E z ( mk 7 )
    ? c { = z vv } {}
    = a ( mk 4 )
    ( is ( look z ) ? c 1 7 )
}

@ pushed b c → v {
    : E a ( mk 1 )
    : E b ( mk 2 )
    : ~ E vv ? c a b
    : ~ E z ( mk 7 )
    = z vv
    : ~ ( Vec E ) w ( vec_new [E] )
    ( vec_push [E] w z )
    ( is . ( vec_at [E] w 0 ) id ? c 1 2 )
}

@ main → i {
    ( reset T ) ( reset F )
    ( owner_reset T ) ( owner_reset F )
    ( pushed T ) ( pushed F )
    ( is gone made )
    ^ 0
}
