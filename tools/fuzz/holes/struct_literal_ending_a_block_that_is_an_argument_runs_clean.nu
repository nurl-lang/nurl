// struct_literal_ending_a_block_that_is_an_argument_runs_clean: `( use { @ B { p 1 } } )`, `p` a parameter of a type with a `% Drop` and no copy. The literal at the end of the block was released whole after the call, `p` with it, and the caller released its value again.
// Closed: a literal that ends a block an argument is, is that argument: it is told what the callee does with it, and a parameter it only lends stays its owner's (__arg_blk_tail).
// AGORA-1861. ASan: heap-use-after-free (right in v0.105.0, which leaked a temporary there instead).
// map: §7.6 | B | runs-clean | - | a struct literal over a parameter with no copy, the end of a block that is an argument: the parameter was released with the literal, and by its owner
$ `stdlib/core/string.nu`

$ `stdlib/core/vec.nu`

: K { i n String t }

: B { K k i z }

: | U { One K Two i }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ use B b → i { ^ . . b k n }

@ use2 B b B d → i { ^ + . . b k n . . d k n }

@ useu U u → i { ^ ?? u { One x → . x n Two n → n } }

@ eat sink B b → i { ^ . . b k n }

@ idg [T] T x → T { ^ x }

@ kw B b i n → i { ^ + . . b k n n }

@ a K p → i { ^ ( use { @ B { p 1 } } ) }

@ b K p → i {
    ^ + 0 ( use {
        : B y @ B { ( mk 7 ) 1 }
        ( nurl_println_int ( use { { @ B { p 2 } } } ) )
        @ B { p . y z }
    } )
}

@ c K p → i { ^ ( use2 { @ B { p 1 } } { @ B { ( mk 8 ) 1 } } ) }

@ d K p → i { ^ ( useu { @ U { One p } } ) }

@ e K p → i { ^ ( use ( idg [B] { @ B { p 1 } } ) ) }

@ g K p → i { ^ ( kw b : { @ B { p 1 } } n : 2 ) }

@ all K p → i { ^ + ( a p ) + ( b p ) + ( c p ) + ( d p ) + ( e p ) ( g p ) }

@ main → i {
    : K k ( mk 10 )
    ( nurl_println_int ( all k ) )
    ( nurl_println_int ( a ( mk 1 ) ) )
    ( nurl_println_int ( b ( mk 2 ) ) )
    ( nurl_println_int ( c ( mk 3 ) ) )
    ( nurl_println_int ( d ( mk 4 ) ) )
    ( nurl_println_int ( e ( mk 5 ) ) )
    ( nurl_println_int ( g ( mk 6 ) ) )
    ( nurl_println_int ( eat { @ B { ( mk 9 ) 1 } } ) )
    ^ - . k n 10
}
