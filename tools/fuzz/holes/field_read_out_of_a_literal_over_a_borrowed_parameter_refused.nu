// field_read_out_of_a_literal_over_a_borrowed_parameter_refused: `^ . @ B { o 1 } z`, `o` a parameter with no copy that the function only borrows. The literal was released at the read, and the caller's value with it.
// Closed: as a literal bound to a name, one that is read where it stands cannot take a borrowed value with no copy.
// Beside AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a borrowed parameter with no copy named in a literal that a number is read out of: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: B { ? H f i z }

@ read B y → i { ^ ?? . y f { T h → + . h n ( string_len . h t ) F → 0 } }

@ f ? H o → i { ^ . @ B { o 1 } z }

@ main → i {
    : ?H a ( mo 9 )
    : i n ( f a )
    ^ ?? a { T x → - + n ( string_len . x t ) 32 F → 1 }
}
