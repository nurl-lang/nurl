// result_with_two_destructors_taken_out_of_a_field_handed_to_a_sink: AGORA-1499: `( es . w r )`, `r` a `!D X` field, D and X each with a destructor
// Such a result has no empty state: the emptied field read as an error of zeros, and X's destructor ran on it.
// map: §7.6 | A2 | rejected | - | AGORA-1499: a result field with a destructor on both sides handed to a `sink` left zeros its struct dropped
$ `stdlib/core/string.nu`

: D { i n String t }
: X { i n String t }

% Drop D { @ drop D a → v { ( nurl_print `d` ) ( nurl_println_int . a n ) } }

% Drop X { @ drop X a → v { ( nurl_print `x` ) ( nurl_println_int . a n ) } }

: W { i a ! D X r }

@ mk i n → !D X { ^ @ !D X { T @ D { n ( string_from `a long string on the heap` ) } } }

@ es sink ! D X q → v {}

@ run i n → v { : W w @ W { n ( mk n ) } : !D X q . w r ( es q ) }

@ main → i { ( run 1 ) ^ 0 }
