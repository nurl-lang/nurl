$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: | E { V ? H W i }

@ mk i n → E { ^ @ E { V @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } } }

@ eat sink ? H x → i { ^ ?? x { T h → ( string_len . h t ) F → 0 } }

@ main → i {
    : ~ i r 0
    ?? ( mk 1 ) { V a → { : ?H vv a = r ( eat vv ) } W n → { = r n } }
    ^ - r 31
}
