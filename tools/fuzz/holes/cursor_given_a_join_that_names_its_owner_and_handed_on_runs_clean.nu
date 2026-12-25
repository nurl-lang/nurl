// cursor_given_a_join_that_names_its_owner_and_handed_on_runs_clean: `: ~ G vv a  = vv ? c a b  ( vec_push [G] w vv )`, G an enum with no copy: `vv` holds the value of `a` already, and the `=` released it before it gave it back.
// Pushed, put into an option and handed back in one; with one owner in both arms; and a struct, which was refused.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1783
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i made 0

: ~ i gone 0

: H { i n String t }

% Drop H { @ drop H x → v { = gone + gone + 1 * 0 ( string_len . x t ) } }

: | G { Full H Bare i }

@ mkh i n → H {
    = made + made 1
    ^ @ H { n ( string_from `a text long enough for the heap` ) }
}

@ mk i n → G { ^ @ G { Full ( mkh n ) } }

@ id G x → i { ^ ?? x { Full h → + . h n * 0 ( string_len . h t ) Bare k → k } }

@ is i a i b → v { ? != a b { ( nurl_eprintln `probe check failed: a wrong value` ) } {} }

@ pushed b c → v {
    : ~ G a ( mk 1 )
    : G b ( mk 2 )
    : ~ G vv a
    = vv ? c a b
    : ( Vec G ) w ( vec_new [G] )
    ( vec_push [G] w vv )
    ( is ( id ( vec_at [G] w 0 ) ) ? c 1 2 )
}

@ one_owner b c → ?G {
    : ~ G a ( mk 3 )
    : ~ G vv a
    = vv ? c a a
    ^ @ ?G { T vv }
}

@ a_struct b c → v {
    : ~ H a ( mkh 4 )
    : H b ( mkh 5 )
    : ~ H vv a
    = vv ? c a b
    : ( Vec H ) w ( vec_new [H] )
    ( vec_push [H] w vv )
    ( is . ( vec_at [H] w 0 ) n ? c 4 5 )
}

@ run b c → v {
    ( pushed c )
    ?? ( one_owner c ) { T g → ( is ( id g ) 3 ) F → ( is 0 1 ) }
    ( a_struct c )
}

@ main → i {
    ( run T ) ( run F )
    ( is gone made )
    ^ 0
}
