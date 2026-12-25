// A generic function called without its type arguments is an error at the
// call, bound to a trait or not (AGORA-1662).
% Run [C] { @ base C self → i }

: Conn { i k }

% Run Conn { @ base Conn self → i { ^ . self k } }

@ twice [C : Run] C c → i { ^ * 2 ( base c ) }

@ pair [A : Run B] A a B b → i { ^ ( base a ) }

@ empty [C : Run] i n → ?C { ^ @ ?C { F } }

@ a Conn c → i { ^ ( twice c ) }

@ b Conn c → i { ^ ( pair c 1 ) }

@ c → v { ?? ( empty 1 ) { T x → {} F → {} } }

@ d ( @ i i ) f → i { ^ ( f [i] 3 ) }

@ main → i { ^ + ( a @ Conn { 4 } ) ( b @ Conn { 4 } ) }
