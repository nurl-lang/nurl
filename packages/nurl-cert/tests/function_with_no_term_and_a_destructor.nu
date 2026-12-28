// AGORA-1644: `W`'s destructor calls a function that has no term, so it has
// none either, and no call shows it: only `main`'s end runs it. What it
// prints is in N.cap all the same.
: W { i n }

unsafe @ raw_of * u p → *u { ^ p }

unsafe @ first s t → i {
    : *u p ( raw_of # *u t )
    ^ # i . p 0
}

% Drop W { @ drop W w → v { ( nurl_println_int + . w n ( first `x` ) ) } }

@ twice i n → i { ^ * n 2 }

@ main → i {
    : W w @ W { ( twice 3 ) }
    ^ - . w n 6
}
