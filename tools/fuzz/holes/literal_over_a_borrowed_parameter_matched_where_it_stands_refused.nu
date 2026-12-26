// literal_over_a_borrowed_parameter_matched_where_it_stands_refused: `?? @ ?B { T @ B { o 1 } } { T b → ( read b ) F → 0 }`, `o` a parameter with no copy that the function only borrows.
// Closed: a match on a literal takes what the literal names.
// Beside AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a borrowed parameter with no copy named in a literal that is matched where it stands: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: B { ? H f i z }

@ read B y → i { ^ ?? . y f { T h → + . h n ( string_len . h t ) F → 0 } }

@ f ? H o → i { ^ ?? @ ?B { T @ B { o 1 } } { T b → ( read b ) F → 0 } }

@ main → i {
    : ?H a ( mo 9 )
    : i n ( f a )
    ^ ?? a { T x → - + n ( string_len . x t ) 71 F → 1 }
}
