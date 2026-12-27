// element_of_a_slice_named_by_a_block_given_away_refused: `: ?H a . v 0  : ?H y { a }  ( eat y )`, `v` a slice of `?H`, `H` with a `% Drop`.
// Closed: the block was taken to move the element out of the slice, which released it too. `: ?H y a` was refused. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a block that ends in the name of a slice's element lends the element, as the name does
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( st n ) } } }

@ eat sink ? H x → i { ^ ?? x { T h → . h n F → -1 } }

@ f → i {
    : [? H v [? H | ( mk 1 )]
    : ?H a . v 0
    : ?H y { a }
    ^ ( eat y )
}

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
