// field_with_a_destructor_viewed_by_a_boxed_trait_object: the same where a trait object boxes the value that views the field (AGORA-1535).
// map: §2.14 | A2 | rejected | - | …by what a trait object boxes
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_print . t v ) ( nurl_println_int . t n ) } }

: N { i n String own }

% Drop N { @ drop N t → v { ( nurl_print `N` ) ( nurl_println_int . t n ) } }

@ mkn i n → N { ^ @ N { n ( string_from `n, on the heap, long enough` ) } }

@ str → String { ^ ( string_from `a text long enough for the heap ` ) }

% Say [T] { @ say T x → v }

% Say Tk { @ say Tk x → v { ( nurl_println_int . x n ) } }

: L { N p % Say t }

@ main → i { : N p ( mkn 1 ) : Tk t @ Tk { ( string_data . p own ) 2 } : L l @ L { p ( dyn Say t ) } ( nurl_println `body` ) ^ 0 }
