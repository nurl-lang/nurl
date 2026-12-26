// parameter_an_arm_selected_named_in_a_literal_refused: `: ?H w ? c o ( mo 2 )  : B y @ B { w 1 }`, `o` a parameter the function only borrows. Where `c` holds, `y` released the caller's value. The join named in the literal itself was refused.
// Closed: a literal asks of a binding of a join what it asks of the join.
// Beside AGORA-1906. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a borrowed parameter with no copy that a join selects, put into a literal by the name of the join: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: B { ? H f i z }

@ read B y → i { ^ ?? . y f { T h → + . h n ( string_len . h t ) F → 0 } }

@ f b c ? H o → i {
    : ?H w ? c o ( mo 2 )
    : B y @ B { w 1 }
    ^ ( read y )
}

@ main → i {
    : ?H a ( mo 9 )
    : i n + ( f T a ) ( f F a )
    ^ ?? a { T x → - + n ( string_len . x t ) 104 F → 1 }
}
