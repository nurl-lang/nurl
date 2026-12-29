// diag_call_of_a_literal.nu — parentheses are a call, never a group
// (AGORA-1380).

@ f i x → i { ^ ( 5 ) }

@ g → i { ( `x` ) ^ ( f ( 5 ) ) }

// …and a call, a value of a type or a slice in a pair of its own is no call.
: P [A B] { A a B b }

@ h → i { ^ ( ( f 5 ) ) }

@ k → i { : p ( @ ( P i i ) { 1 2 } ) ^ . p a }

@ l → i { ^ . ( [i | 1 2] ) 0 }

@ m → i { : g ( \ i x → i { ^ x } ) ^ ( g 1 ) }

@ main → i { ^ 0 }
