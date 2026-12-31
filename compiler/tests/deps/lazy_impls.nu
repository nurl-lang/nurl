// What a program that uses a library may reach by no name of its own:
// compiler/tests/lazy_library_impls.nu imports it from `deps/`, as an installed
// package's modules lie, whose code is compiled as far as it is reached.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// An enum with a payload that has a destructor, and nobody uses either.
: Unused { i a }

% Drop Unused { @ drop Unused r → v { ( nurl_println `drop Unused` ) } }

: | Shape { Has Unused Bare }

% Speaker [T] { @ speak T self → i }

: Dog { i a }

% Speaker Dog { @ speak Dog d → i { ^ . d a } }

@ mkdog i a → %Speaker { ^ ( dyn Speaker @ Dog { a } ) }

: Loud { i a }

% Drop Loud { @ drop Loud r → v { ( nurl_print `drop Loud ` ) ( nurl_println_int . r a ) } }

// Its defaults use what no program that implements it names.
% Barks [T] {
    @ bark T self → i { ^ ( speak ( mkdog 5 ) ) }
    @ howl T self → i {
        : ( Vec Loud ) v ( vec_new [Loud] )
        ( vec_push [Loud] v @ Loud { 6 } )
        ^ ( vec_len [Loud] v )
    }
}

// A type whose name begins as a file's own function's would: types are nobody's own.
% Named [T] { @ num T self → i @ twice T self → i { ^ * 2 ( num self ) } }

: __Hidden { i a }

% Named __Hidden { @ num __Hidden self → i { ^ + 100 . self a } }

% Drop __Hidden { @ drop __Hidden r → v { ( nurl_print `drop __Hidden ` ) ( nurl_println_int . r a ) } }

// A value of a type that the program does not name.
: Quiet { i a }

% Named Quiet { @ num Quiet self → i { ^ . self a } }

% Drop Quiet { @ drop Quiet r → v { ( nurl_print `drop Quiet ` ) ( nurl_println_int . r a ) } }

@ quiet i a → Quiet { ^ @ Quiet { a } }

@ numbers [T : Named] T x T y → i { ^ + ( num x ) ( twice y ) }
