$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: B { ? H f i z }

@ mk i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ id ? H x → ?H { ^ x }

@ read B x → i { ^ ?? . x f { T h → ( string_len . h t ) F → 0 } }

@ f b c → i {
    : ?H a ( mk 1 )
    : ?H k ( id ? c a ( mk 2 ) )
    : B y @ B { k 1 }
    ^ ( read y )
}

@ main → i { ^ - + ( f T ) ( f F ) 62 }
