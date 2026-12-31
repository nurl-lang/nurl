// diag_type_called.nu — a value of a struct, an enum, an option or a result
// is made with '@', and a type's name is no function: `( P 1 2 )` is another
// language's constructor. The message gives the line in NURL (AGORA-1380).

$ `stdlib/core/string.nu`

: P { i x i y }

: | E { A i B }

@ made → i { : P p ( P 1 2 ) ^ . p x }

@ bare → i { : P p P ^ . p x }

@ variant → E { ^ ( A 1 ) }

@ text s x → String { ^ ( String x ) }

@ number i x → i { ^ ( i x ) }

@ option i x → ?i { ^ ( Some x ) }

@ result i x → !i s { ^ ( Ok x ) }

@ failed s e → !i s { ^ ( Err e ) }

@ bound i x → i { : ?i o ( Some x ) ^ x }

@ bound_error → i { : !i s r ( Err ) ^ 0 }

@ string_made s x → s { ^ @ s { x } }

// A generic one is made with its type arguments: '@ Box { 1 }' is refused too.
: Box [T] { T held }

@ generic → i { : ( Box i ) b ( Box 1 ) ^ . b held }

@ main → i { ^ 0 }
