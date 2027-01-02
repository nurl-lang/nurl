// option_matched_out_of_a_choice_and_another_handed_back_runs_clean: a match over a choice of options whose arms hand back the parameter that one of them was
// The choice took the option over, and the arm handed it back
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: what a match reads stays with who has it, unless an arm takes the payload
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

// Each value has a bit of its own: one release too many cannot make up for one too few. A
// value of zeros, which nobody made, has none.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_bad 0
: ~ i g_sum 0

@ born → i { : i b g_next = g_next * g_next 2 ^ b }

@ over i b → v { ? | == b 0 != 0 & g_gone b { = g_twice + g_twice 1 } {} = g_gone | g_gone b }

@ keep i x → v { = g_sum + g_sum x }

@ settle s name → v {
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln ( nurl_str_cat `released twice, or never: ` name ) ) = g_bad 1 } {}
    = g_next 1
    = g_gone 0
    = g_twice 0
}

: H { i n i bit String s }

% Drop H { @ drop H h → v { ( over . h bit ) } }

@ mk i n → H { ^ @ H { n ( born ) ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

@ ro ? H o → i { ^ ?? o { T v → . v n F → 0 } }

@ f1 ? H a i k → ?H { ^ ?? ? > k 1 a @ ?H { F } { T w → a F → @ ?H { T ( mk 7 ) } } }

@ f2 ? H a i k → ?H { ^ ?? ? > k 1 a @ ?H { F } { T w → @ ?H { T ( mk 7 ) } F → @ ?H { T ( mk 7 ) } } }

@ f3 ? H a i k → ?H { ^ ?? a { T w → a F → @ ?H { T ( mk 7 ) } } }

@ f4 ? H a i k → ?H { ^ ?? ? > k 1 ( id [? H] a ) @ ?H { F } { T w → a F → @ ?H { T ( mk 7 ) } } }

@ f5 ? H a i k → ?H { ^ ?? ? > k 1 a ( id [? H] @ ?H { F } ) { T w → a F → @ ?H { T ( mk 7 ) } } }

@ f6 ? H a i k → ?H { ^ ? ?? ? > k 1 a @ ?H { F } { T w → T F → F } a @ ?H { T ( mk 7 ) } }

@ f7 ? H a i k → ?H { ?? ? > k 1 a @ ?H { F } { T w → { ^ a } F → { ^ @ ?H { T ( mk 7 ) } } } }

@ f8 ? H a i k → ?H { ^ ?? ? > k 1 @ ?H { F } a { T w → a F → @ ?H { T ( mk 7 ) } } }
// m3
@ c1 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f1 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// a
@ c2 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f2 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// b
@ c3 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f3 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// c
@ c4 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f4 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// d
@ c5 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f5 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// g
@ c6 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f6 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// h
@ c7 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f7 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }
// i
@ c8 i k → v { { : ?H l @ ?H { T ( mk 5 ) } { : ?H y ( f8 l k ) { : i vv ( ro y ) ( keep vv ) } } { : i vv ( ro l ) ( keep vv ) } } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `m3` )
        ( c2 k ) ( settle `a` )
        ( c3 k ) ( settle `b` )
        ( c4 k ) ( settle `c` )
        ( c5 k ) ( settle `d` )
        ( c6 k ) ( settle `g` )
        ( c7 k ) ( settle `h` )
        ( c8 k ) ( settle `i` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
