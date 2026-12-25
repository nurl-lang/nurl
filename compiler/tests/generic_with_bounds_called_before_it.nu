// A generic function is one whatever its type parameters look like: bound to
// traits, or more than three. Called above its declaration, and beside a
// plain function of its name (AGORA-1662).
$ `stdlib/core/string.nu`
$ `stdlib/core/io.nu`

@ main → i {
    ( nurl_println_int ( twice [Conn] @ Conn { 4 } ) )
    ( nurl_println_int ( four [i b i s] 1 T 3 `x` ) )
    : ~ i n 4
    ( bump [i] n 3 )
    ( nurl_println_int n )
    ( nurl_println_int ( eat [String] ( string_from `a text that is long enough` ) ) )
    ( nurl_println_int ( both 1 ) )
    ( nurl_println_int ( both [Conn] @ Conn { 9 } ) )
    ( nurl_println_int ( nested [Conn] @ Conn { 5 } ) )
    ^ 0
}

% Run [C] { @ base C self → i }

% Show2 [C] { @ show2 C self → i }

: Conn { i k }

% Run Conn { @ base Conn self → i { ^ . self k } }

% Show2 Conn { @ show2 Conn self → i { ^ + 1 . self k } }

% Run i { @ base i self → i { ^ self } }

% Run String { @ base String self → i { ^ ( string_len self ) } }

@ twice [C : Run] C c → i { ^ * 2 ( base c ) }

@ four [A B C D] A a B b C c D d → i { ^ ? b { + # i 4 # i 0 } { 0 } }

@ bump [C : Run] inout C c i by → v { ( nurl_println_int + ( base c ) by ) }

@ eat [C : Run] sink C c → i { ^ ( base c ) }

@ both [C : Run : Show2] C c → i { ^ + ( base c ) ( show2 c ) }

@ both i n → i { ^ n }

@ nested [C : Run] C c → i { ^ ( twice [C] c ) }
