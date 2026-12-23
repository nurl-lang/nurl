// right: d1
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { i n String t }
: X { i n String t }

% Drop D { @ drop D a → v { ( nurl_print `d` ) ( nurl_println_int . a n ) } }

% Drop X { @ drop X a → v { ( nurl_print `x` ) ( nurl_println_int . a n ) } }

: W { i a ! D X r }

@ mk i n → !D X { ^ @ !D X { T @ D { n ( string_from `a long string on the heap` ) } } }

@ es sink ! D X q → v {}

@ main → i {
    : ( Vec W ) v ( vec_new [W] )
    ( vec_push [W] v @ W { 1 ( mk 1 ) } )
    ~ e v { ( es . e r ) }
    ^ 0
}
