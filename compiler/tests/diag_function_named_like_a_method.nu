// nurlc writes the method `say` of `% Say B` under the name `say__B`: a
// function of the program with that name was called in its place (AGORA-1552).
% Say [T] { @ say T x → i }

: B { i n }

@ say__B i a → i { ^ a }

% Say B { @ say B b → i { ^ . b n } }

@ main → i { : B b @ B { 3 } ^ ( say__B . b n ) }
