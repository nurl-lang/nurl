// variant_literal_argument_over_a_parameter_with_no_copy_handed_back_runs_clean: `( keep @ U { One p } )`, p an `in` parameter with a `% Drop`, `keep` handing its argument back or putting it into its result: the box the variant keeps p in is the literal's own and goes with the result, so p goes in it, as in `^ @ U { One p }`. The result and the caller released it.
// A struct in the box, `@ V { Bk @ B { l 1 } }`, over a local as well: a callee that only reads the literal releases the box, and `l` its value.
// map: §7.6 | A2 | runs-clean | - | AGORA-1831
$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

: | U { One K Two K K None }

: | V { Bk B Nn }

: H { U u i q }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ read U u → i { ^ ?? u { One k → . k n Two a b → + . a n . b n None → 0 } }

@ look V v → i { ^ ?? v { Bk b → . . b k n Nn → 0 } }

@ same U u → U { ^ u }

@ keep U u → H { ^ @ H { u 1 } }

@ f1 K p → i { ^ ( read ( same @ U { One p } ) ) }

@ f2 K p → i { : H h ( keep @ U { Two p ( mk 5 ) } ) ^ ( read . h u ) }

@ f3 K p → i { ^ ( look @ V { Bk @ B { p 1 } } ) }

@ f4 → i {
    : K l ( mk 6 )
    ^ ( look @ V { Bk @ B { l 1 } } )
}

@ f5 K p → i {
    : ~ i s 0
    : ~ i k 0
    ~ < k 2 { = k + k 1 = s + s ( read @ U { Two p ( mk 7 ) } ) }
    ^ s
}

@ main → i {
    ( nurl_println_int ( f1 ( mk 1 ) ) )
    ( nurl_println_int ( f2 ( mk 2 ) ) )
    ( nurl_println_int ( f3 ( mk 3 ) ) )
    ( nurl_println_int ( f4 ) )
    ( nurl_println_int ( f5 ( mk 4 ) ) )
    : K a ( mk 8 )
    ( nurl_println_int + ( f3 a ) ( f5 a ) )
    ( nurl_println_int ( f1 a ) )
    ^ 0
}
