// `( app f { = f ( add 2 ) 4 } )`: the closure is read before `= f` releases its environment.
// Beside AGORA-1926: a raw string is read the same way.
// map: §2.10 | A2 | rejected | - | a view of a closure that is given a new value ends
@ add i k → ( @ i i ) { ^ \ i a → i { ^ + a k } }

@ app ( @ i i ) f i n → i { ^ ( f n ) }

@ main → i {
    : ~ ( @ i i ) f ( add 1 )
    ( nurl_println_int ( app f { = f ( add 2 ) 4 } ) )
    ^ 0
}
