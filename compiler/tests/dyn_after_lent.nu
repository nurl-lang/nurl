// Test: a `( dyn Trait v )` made right after a call that only lends its result is
// a value of its own: a method called on what `lent` lends takes it whole, as it
// takes what a function hands over. (It was refused as borrowed.)
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

% Shape [T] { @ area T self → i }

: Sq { i a String name }

% Shape Sq { @ area Sq self → i { ^ * . self a . self a } }

% Drop Sq { @ drop Sq x → v { ( nurl_print `drop ` ) ( nurl_println ( string_data . x name ) ) } }

% Taker [T] { @ take T self i n sink % Shape s → i }

: Tk { i k }

% Taker Tk { @ take Tk self i n sink % Shape s → i { ^ + n + . self k ( area s ) } }

: Holds { % Taker t }

@ lent Holds h → %Taker { ^ . h t }

@ sq i a s name → Sq { ^ @ Sq { a ( string_from name ) } }

@ on_field Holds h → i { ^ ( take . h t 1 ( dyn Shape ( sq 3 `one` ) ) ) }

@ on_lent Holds h → i { ^ ( take ( lent h ) 1 ( dyn Shape ( sq 4 `two` ) ) ) }

@ on_lent_literal Holds h → i { ^ ( take ( lent h ) 1 ( dyn Shape @ Sq { 5 ( string_from `three` ) } ) ) }

@ bound Holds h → i {
    : %Taker t ( lent h )
    ^ ( take t 1 ( dyn Shape ( sq 6 `four` ) ) )
}

@ main → i {
    : Holds h @ Holds { ( dyn Taker @ Tk { 2 } ) }
    ( nurl_println_int ( on_field h ) )
    ( nurl_println_int ( on_lent h ) )
    ( nurl_println_int ( on_lent_literal h ) )
    ( nurl_println_int ( bound h ) )
    ^ 0
}
