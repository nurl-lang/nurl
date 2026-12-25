// value_with_no_copy_given_to_an_inout_parameter_runs_clean: `= z x`, z `inout`, x a `sink` parameter, a local, a call's result: the value moves over, the old one is released once
// main 490c1de6a: refused, "a borrowed 'H' would have to be copied here"; and of an enum, accepted: x was stored and released as well, a use after free.
// map: §2.2 | A2 | runs-clean | - | AGORA-1516: a value with no copy given to an `inout` parameter
$ `stdlib/core/string.nu`

: ~ i g_live 0
: H { i n String t }
: | E { V H W i }

% Drop H { @ drop H h → v { = g_live - g_live 1 } }

@ mk i n → H { = g_live + g_live 1 ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mke i n → E { ^ @ E { V ( mk n ) } }

@ h_sink inout H z sink H x → v { = z x }

@ h_local inout H z i n → v { : H x ( mk n ) = z x }

@ h_arm inout H z sink H x b c → v { ? c { = z x } {} }

@ o_sink inout ? H z sink ? H x → v { = z x }

@ r_sink inout ! H i z sink ! H i x → v { = z x }

@ e_sink inout E z sink E x → v { = z x }

@ e_local inout E z i n → v { : E x ( mke n ) = z x }

@ run → i {
    : ~ H a ( mk 1 )
    ( h_sink a ( mk 2 ) )
    ( h_local a 3 )
    ( h_arm a ( mk 4 ) T )
    ( h_arm a ( mk 5 ) F )
    : ~ ? H o @ ?H { T ( mk 6 ) }
    ( o_sink o @ ?H { T ( mk 7 ) } )
    : ~ ! H i r @ !H i { T ( mk 8 ) }
    ( r_sink r @ !H i { F 9 } )
    : ~ E e ( mke 10 )
    ( e_sink e ( mke 11 ) )
    ( e_local e 12 )
    : i oe ?? o { T h → . h n F → 0 }
    : i en ?? e { V h → . h n W n → n }
    ^ + . a n + oe en
}

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    : i r ( run )
    ( check == r 23 `the values that were given` )
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
