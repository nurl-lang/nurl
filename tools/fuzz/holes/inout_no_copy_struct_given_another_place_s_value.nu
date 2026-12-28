// `= d ( id c )`, both `inout` parameters of a struct with a `% Drop`: two places would hold one value.
// Beside AGORA-1919: only the value's own place takes it back.
// map: §2.2 | A2 | rejected | - | a lend of one place given to another needs a copy, and there is none
$ `stdlib/core/string.nu`

: H { String s i n }

% Drop H { @ drop H x → v { ( nurl_println_int . x n ) } }

@ mk i n → H { ^ @ H { ( string_from `a text long enough for the heap` ) n } }

@ id H x → H { ^ x }

@ maybe H x i n → H { ^ ? > n 5 x ( mk n ) }

@ run inout H c inout H d → v { = d ( id c ) }

@ main → i {
    : ~ H a ( mk 1 )
    : ~ H b ( mk 2 )
    ( run a b )
    ( nurl_println_int + . a n . b n )
    ^ 0
}
