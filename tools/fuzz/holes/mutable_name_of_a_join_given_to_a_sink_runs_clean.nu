// mutable_name_of_a_join_given_to_a_sink_runs_clean: `: ~ E y ? c x z  ( eat y )`, E with a `% Drop`, `x` a `sink` parameter and `z` one that is only lent: on the runs that chose `z` its owner released it again. `: E y` was right.
// By `=`, in a block, through a second name, pushed, put into a literal and handed back; with a local and a fresh value in an arm; of a type with a copy as well.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1783, AGORA-1784
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i made 0

: ~ i gone 0

: E { String s i id }

% Drop E { @ drop E x → v { = gone + gone + 1 * 0 ( string_len . x s ) } }

: H { i i E e }

: R { String s i id }

@ mk i n → E {
    = made + made 1
    ^ @ E { ( string_from `a text long enough for the heap` ) n }
}

@ is i a i b → v { ? != a b { ( nurl_eprintln ( nurl_str_cat3 ( nurl_str_int a ) ` where it should be ` ( nurl_str_cat ( nurl_str_int b ) ` - probe check failed: a wrong value` ) ) ) } {} }

@ eat sink E x i n → v { ( is . x id n ) ( is ( string_len . x s ) 31 ) }

@ named sink E x E z i n → v {
    : ~ E y ? > n 2 x z
    ( eat y ? > n 2 1 2 )
}

@ assigned sink E x E z i n → v {
    : ~ E y ( mk 9 )
    = y { ? > n 2 x z }
    ( eat y ? > n 2 1 2 )
}

@ through_a_local sink E x i n → v {
    : E l ( mk 2 )
    : ~ E y0 ? > n 2 x l
    : E y y0
    : ~ ( Vec E ) w ( vec_new [E] )
    ( vec_push [E] w y )
    ( is . ( vec_at [E] w 0 ) id ? > n 2 1 2 )
}

@ in_a_literal sink E x i n → H {
    : E l ( mk 2 )
    : ~ E y ? > n 2 x l
    ^ @ H { 1 y }
}

@ given_away E x i n i c → E {
    ? > c 0 { ( eat x 1 ) } {
        : ~ E y ? > n 2 x ( mk 9 )
        ^ y
    }
    ^ ( mk 100 )
}

@ given_away_by_a_closure E x i n i c → E {
    ? > c 0 {
        : ( @ v ) k \ → v { ( eat x 1 ) }
        ( k )
    } {
        : ~ E y ? > n 2 x ( mk 9 )
        ^ y
    }
    ^ ( mk 100 )
}

@ eatr sink R x → i { ^ + . x id * 0 ( string_len . x s ) }

@ copied sink R x R z i n → i {
    : ~ R y ? > n 2 x z
    ^ ( eatr y )
}

@ mr i n → R { ^ @ R { ( string_from `a text long enough for the heap` ) n } }

@ run → v {
    : ~ i n 1
    ~ < n 6 {
        ( named ( mk 1 ) ( mk 2 ) n )
        ( assigned ( mk 1 ) ( mk 2 ) n )
        ( through_a_local ( mk 1 ) n )
        : H h ( in_a_literal ( mk 1 ) n )
        ( is . . h e id ? > n 2 1 2 )
        : E a ( given_away ( mk 1 ) n 0 ) ( is . a id ? > n 2 1 9 )
        : E b ( given_away ( mk 1 ) n 1 ) ( is . b id 100 )
        : E d ( given_away_by_a_closure ( mk 1 ) n 0 ) ( is . d id ? > n 2 1 9 )
        : E e ( given_away_by_a_closure ( mk 1 ) n 1 ) ( is . e id 100 )
        ( is ( copied ( mr 1 ) ( mr 2 ) n ) ? > n 2 1 2 )
        = n + n 3
    }
}

@ main → i {
    ( run )
    ( is gone made )
    ^ 0
}
