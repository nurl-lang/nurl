// right: drop 4 | 9 | drop 9
// Two names of an arm are swapped, and the one that has the caller's value is handed back
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ f H p i k → H {
    ^ ? > k 0 {
        : ~ H a ( mk 4 )
        : ~ H b p
        : H t a
        = a b
        = b t
        a
    } p
}

@ main → i {
    : H l ( mk 9 )
    { : H y ( f l 1 ) ( nurl_println_int . y n ) }
    ^ 0
}
