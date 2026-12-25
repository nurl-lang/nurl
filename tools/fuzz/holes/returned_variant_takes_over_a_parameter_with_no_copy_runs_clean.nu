// returned_variant_takes_over_a_parameter_with_no_copy_runs_clean: `@ q K h → U { ^ @ U { One h } }`, K with a `% Drop`: the result was a lend of h, and the box the variant keeps it in leaked.
// The box is a value of the literal's own, so h goes into the result, as beside any other: a temporary handed to `q` lives in it. The same nested, and through an option.
// map: §7.6 | A2 | runs-clean | - | AGORA-1805
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: Bk { K k i z }

: | U { One K Two K K Bx Bk None }

: S { U u i z }

@ one K h → U { ^ @ U { One h } }

@ two K h → U { ^ @ U { Two h ( mk 9 ) } }

@ nested K h → U { ^ @ U { Bx @ Bk { h 1 } } }

@ opt K h → ?U { ^ @ ?U { T @ U { One h } } }

@ field K h → S { ^ @ S { @ U { One h } 1 } }

@ show U u → i { ^ ?? u { One k → . k n Two a b → + . a n . b n Bx b → . . b k n None → 0 } }

@ main → i {
    ( nurl_println_int ( show ( one ( mk 1 ) ) ) )
    : U u ( two ( mk 2 ) )
    ( nurl_println_int ( show u ) )
    ( nurl_println_int ( show ( nested ( mk 3 ) ) ) )
    ?? ( opt ( mk 4 ) ) { T e → { ( nurl_println_int ( show e ) ) } F → {} }
    : S s ( field ( mk 5 ) )
    ( nurl_println_int ( show . s u ) )
    ^ 0
}
