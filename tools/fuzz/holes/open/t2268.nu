// right: 1 | drop 1 | drop 2
// The result of a call that took a named argument over into one struct of several, standing as an argument
$ `stdlib/core/io.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: B { H f }

@ mk i n → H { ^ @ H { n } }

: P { B p B q }

@ f H a → P { ^ @ P { @ B { a } @ B { ( mk 2 ) } } }

@ see P x → v { ( nurl_println_int . . . x p f n ) }

@ main → i {
    : H l ( mk 1 )
    ( see ( f l ) )
    ^ 0
}
