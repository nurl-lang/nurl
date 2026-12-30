// option_element_of_a_loop_with_no_copy_taken_by_a_callee_runs_clean: AGORA-1982 — a `~` loop's element that is an option of a value with no copy, `~ a v { ( keep a ) }` with `v` a `( Vec ?H )`, handed to a function that keeps or releases it: the element was not taken out of its container, which released it as well. Use after free, and a destructor run twice.
// map: §7.6 | B | runs-clean | - | AGORA-1982: an element (or a field of one) whose slot can be left empty, a handle or an option of a value with no copy, is taken out of its container by what takes it over
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0

: ~ i g_gone 0

: H { String t i n }

% Drop H { @ drop H h → v { = g_gone + g_gone ( string_len . h t ) } }

@ mk i n → H { : String t ( string_from `a string that is long enough` ) = g_made + g_made ( string_len t ) ^ @ H { t n } }

: WithO { ? H o i k }

@ keep ? H x → i { : ( Vec ? H ) q ( vec_new [? H] ) ( vec_push [? H] q x ) ^ ( vec_len [? H] q ) }

@ keep_any [A] A x → i { : ( Vec A ) q ( vec_new [A] ) ( vec_push [A] q x ) ^ ( vec_len [A] q ) }

@ maybe ? H x b c → i { ? c { ^ ( keep x ) } {} ^ 0 }

@ three → ( Vec ? H ) {
    : ( Vec ? H ) v ( vec_new [? H] )
    ( vec_push [? H] v @ ?H { T ( mk 1 ) } )
    ( vec_push [? H] v @ ?H { F } )
    ( vec_push [? H] v @ ?H { T ( mk 3 ) } )
    ^ v
}

@ of_a_vec → i { : ~ i r 0 : ( Vec ? H ) v ( three ) ~ a v { = r + r ( keep a ) } ^ r }

@ of_a_generic → i { : ~ i r 0 : ( Vec ? H ) v ( three ) ~ a v { = r + r ( keep_any [? H] a ) } ^ r }

@ on_some_rounds b first → i {
    : ~ i r 0
    : ~ b c first
    : ( Vec ? H ) v ( three )
    ~ a v { = r + r ( maybe a c ) = c ! c }
    ^ r
}

@ of_a_slice → i { : ~ i r 0 : [? H v [? H | @ ?H { T ( mk 5 ) } @ ?H { T ( mk 6 ) }] ~ a v { = r + r ( keep a ) } ^ r }

@ a_field_of_one → i {
    : ~ i r 0
    : ( Vec WithO ) v ( vec_new [WithO] )
    ( vec_push [WithO] v @ WithO { @ ?H { T ( mk 7 ) } 1 } )
    ( vec_push [WithO] v @ WithO { @ ?H { F } 2 } )
    ~ a v { = r + r ( keep . a o ) }
    ^ r
}

@ report i got i want → v {
    ( nurl_println_int got )
    ? != got want { ( nurl_eprintln `probe check failed: wrong answer` ) } {}
    ? != g_made g_gone { ( nurl_eprintln `probe check failed: a value released twice, or not at all` ) } {}
}

@ main → i {
    ( report ( of_a_vec ) 3 )
    ( report ( of_a_generic ) 3 )
    ( report ( on_some_rounds F ) 1 )
    ( report ( on_some_rounds T ) 2 )
    ( report ( of_a_slice ) 2 )
    ( report ( a_field_of_one ) 2 )
    ^ 0
}
