// `( app . c f { = . c f ( add 2 ) 4 } )`: the closure of a field, read before the field is given a new one.
// Beside AGORA-1926.
// map: §2.10 | A2 | rejected | - | a view of a closure that is given a new value ends
: C { ( @ i i ) f i n }

@ add i k → ( @ i i ) { ^ \ i a → i { ^ + a k } }

@ app ( @ i i ) f i n → i { ^ ( f n ) }

@ main → i {
    : ~ C c @ C { ( add 1 ) 1 }
    ( nurl_println_int ( app . c f { = . c f ( add 2 ) 4 } ) )
    ^ 0
}
