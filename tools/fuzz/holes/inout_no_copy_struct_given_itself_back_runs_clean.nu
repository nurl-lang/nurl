// `= c ( id c )`, `c` an `inout` parameter of a struct with a `% Drop`: the value stays where it is.
// Refused before (AGORA-1919), as a lend of a local that ends with the function.
// map: §2.2 | A2 | runs-clean | - | an inout place of a type with no copy is given its own value back
$ `stdlib/core/string.nu`

: H { String s i n }

% Drop H { @ drop H x → v { ( nurl_println_int . x n ) } }

@ mk i n → H { ^ @ H { ( string_from `a text long enough for the heap` ) n } }

@ id H x → H { ^ x }

@ maybe H x i n → H { ^ ? > n 5 x ( mk n ) }

@ run inout H c i n → v { = c ( id c ) = c ( maybe c n ) = c ( id ( id c ) ) }

@ main → i {
    : ~ H a ( mk 1 )
    ( run a 9 )
    ( run a 2 )
    ( nurl_println_int . a n )
    ^ 0
}
