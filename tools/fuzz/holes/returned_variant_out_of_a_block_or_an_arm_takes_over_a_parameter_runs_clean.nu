// returned_variant_out_of_a_block_or_an_arm_takes_over_a_parameter_runs_clean: `^ { @ U { One p } }` and `^ ? c { @ U { One p } } { @ U { One q } }`, p and q `in` parameters with a `% Drop`: the box is the result's own, and p goes in it, as in `^ @ U { One p }`. The box, and the value of a temporary argument, were released by nobody; out of the arms of a `??` the value was released twice.
// The parameter whose arm did not run is released where its owner ends.
// map: §7.6 | A2 | runs-clean | - | AGORA-1805
$ `stdlib/core/string.nu`

: K { i n String t }

: | U { One K Two K K None }

: Su { U u i z }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ read U u → i { ^ ?? u { One k → . k n Two a b → + . a n . b n None → 0 } }

@ blk K p → U { ^ { ( nurl_print `x` ) @ U { One p } } }

@ deep K p → Su { ^ { { @ Su { @ U { One p } 3 } } } }

@ opt K p → ?U { ^ { @ ?U { T @ U { Two p ( mk 5 ) } } } }

@ arms b c K p K q → U { ^ ? c { @ U { One p } } { @ U { One q } } }

@ bare b c K p K q → U { ^ ? c @ U { One p } @ U { One q } }

@ mat ? i o K p K q → U { ^ ?? o { T x → { @ U { One p } } F → @ U { One q } } }

@ some b c K p → U { ^ { ? c @ U { One p } @ U { None } } }

@ run b c → v {
    ( nurl_println_int ( read ( arms c ( mk 11 ) ( mk 12 ) ) ) )
    ( nurl_println_int ( read ( bare c ( mk 13 ) ( mk 14 ) ) ) )
    ( nurl_println_int ( read ( mat ? c @ ?i { T 1 } @ ?i { F } ( mk 15 ) ( mk 16 ) ) ) )
    ( nurl_println_int ( read ( some c ( mk 17 ) ) ) )
    : K a ( mk 21 )
    : K b2 ( mk 22 )
    : U r ( arms c a b2 )
    ( nurl_println_int ( read r ) )
}

@ main → i {
    ( nurl_println_int ( read ( blk ( mk 1 ) ) ) )
    : Su s ( deep ( mk 2 ) )
    ( nurl_println_int ( read . s u ) )
    : K a ( mk 3 )
    ?? ( opt a ) { T u → { ( nurl_println_int ( read u ) ) } F → {} }
    ( run T )
    ( run F )
    ^ 0
}
