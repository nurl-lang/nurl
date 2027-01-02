// right: drop 3 | 9 | drop 9
// A name of an arm is given a local of the arm on some runs, and handed back
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ f H p i k → H {
    ^ ? > k 0 {
        : H j ( mk 3 )
        : ~ H a p
        ? > k 1 { = a j } {}
        a
    } p
}

@ main → i {
    : H l ( mk 9 )
    { : H y ( f l 1 ) ( nurl_println_int . y n ) }
    ^ 0
}
