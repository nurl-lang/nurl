// struct_literal_ending_a_returned_block_runs_clean: `^ { @ B { p 1 } }`, `p` a parameter of a type with a `% Drop` and no copy. The literal took `p` over as one the function kept, while the function answered that it lends `p`: the caller handed a temporary in, and nobody released it (v0.105.0 dropped a named argument twice instead).
// Closed: a literal that ends the block a `^` hands back is handed back as `^ @ B { p 1 }` is, a parameter in it lent by the same rules (__ret_blk_tail).
// AGORA-1861. LSan: 32 bytes leaked.
// map: §7.6 | B | runs-clean | - | a struct literal over a parameter with no copy, the end of a block handed back: the temporary argument was released by nobody
$ `stdlib/core/string.nu`

: K { i n String t }

: B { K k i z }

: C { K k K l }

% Drop K { @ drop K h → v { ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

// The block alone, in another block, after statements with literals of their own.
@ f K p → B { ^ { @ B { p 1 } } }

@ g K p → B { { : i z 1 { @ B { p z } } } }

@ h K p → B {
    ^ {
        : B y @ B { ( mk 7 ) 1 }
        ( nurl_println_int . . y k n )
        @ B { p 1 }
    }
}

@ o K p → ?B { ^ { @ ?B { T @ B { p 1 } } } }

// Beside a value of its own the parameter is taken over.
@ w K p → C { ^ { @ C { p ( mk 8 ) } } }

// Beside a return of a value of its own, by path.
@ e b c K p → B {
    ? c { ^ { @ B { p 1 } } } {}
    ^ { @ B { ( mk 9 ) 1 } }
}

@ main → i {
    { : B b ( f ( mk 1 ) ) ( nurl_println_int . . b k n ) }
    { : B b ( g ( mk 2 ) ) ( nurl_println_int . . b k n ) }
    { : B b ( h ( mk 3 ) ) ( nurl_println_int . . b k n ) }
    { : ?B b ( o ( mk 4 ) ) ( nurl_println_int ?? b { T x → . . x k n F → 0 } ) }
    { : C b ( w ( mk 5 ) ) ( nurl_println_int . . b l n ) }
    { : B b ( e T ( mk 6 ) ) ( nurl_println_int . . b k n ) }
    { : B b ( e F ( mk 6 ) ) ( nurl_println_int . . b k n ) }
    : K a ( mk 10 )
    { : B b ( f a ) ( nurl_println_int . . b k n ) }
    { : B b ( g a ) ( nurl_println_int . . b k n ) }
    { : B b ( h a ) ( nurl_println_int . . b k n ) }
    { : B b ( e F a ) ( nurl_println_int . . b k n ) }
    ^ - . a n 10
}
