// struct_literal_out_of_a_match_arm_lends_its_parameter_runs_clean: `^ ?? o { T x → @ B { p 1 } F → @ B { q 1 } }`, p and q parameters with a `% Drop` that the caller keeps: the result lends the one its arm names, and was released with it.
// map: §7.6 | A2 | runs-clean | - | AGORA-1861
$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ f ? i o K p K q → B { ^ ?? o { T x → @ B { p 1 } F → @ B { q 1 } } }

@ main → i {
    : K a ( mk 1 )
    : K c ( mk 2 )
    : B b ( f @ ?i { T 1 } a c )
    ^ - . . b k n 1
}
