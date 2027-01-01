// right: drop 2 | 1 | drop 1
// A local of a value block on an arm, where the block ends in a field of a parameter and a call takes the block
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ f i c B a → H { ^ ? > c 1 . a f ( id [H] { : H z ( mk 2 ) . a f } ) }

@ main → i {
    : B l @ B { ( mk 1 ) }
    ( nurl_println_int . ( f 0 l ) n )
    ^ 0
}
