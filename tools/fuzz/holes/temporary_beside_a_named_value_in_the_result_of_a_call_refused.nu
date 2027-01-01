// temporary_beside_a_named_value_in_the_result_of_a_call_refused: a function puts its two parameters into one struct; one argument is a temporary, the other a name
// The temporary went on with the result, whose destructor ended the named value too, and that one's owner ended it again (AGORA-2263)
// map: §7.6 | A2 | rejected | - | AGORA-2263: a result that is owned in part and lent in part can be neither released nor left alone
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: H { i n }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: B { H f }

: P { B p B q }

@ mk i n → H { ^ @ H { n } }

@ pair B a B b → P { ^ @ P { a b } }

@ sum P x → i { ^ + . . . x p f n . . . x q f n }

@ main → i {
    : B l @ B { ( mk 5 ) }
    ( nurl_println_int ( sum ( pair @ B { ( mk 6 ) } l ) ) )
    ^ 0
}
