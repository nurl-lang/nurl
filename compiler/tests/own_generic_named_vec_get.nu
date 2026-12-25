// A program that does not use the library's `vec_get` may have one of its own:
// its result is what its body hands back, no lend of an element.
: E { i n }

% Drop E { @ drop E e → v { ( nurl_print `drop ` ) ( nurl_println_int . e n ) } }

@ vec_get [A] A x i k → ?E { ^ @ ?E { T @ E { k } } }

@ main → i {
    ?? ( vec_get [i] 3 4 ) { T e → { ( nurl_println_int . e n ) } F → {} }
    : ?E kept ( vec_get [i] 3 5 )
    ( nurl_println `end` )
    ^ 0
}
