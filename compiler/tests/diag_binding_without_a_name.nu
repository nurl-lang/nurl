// diag_binding_without_a_name.nu — a type's name behind the ':' is the
// binding's type: `: s `text`` has no name. The message writes the line, with
// a name, or with another one where the word was meant as it (AGORA-1380).

@ text → i { : s `text` ^ 0 }

@ sum → i { : i + 1 2 ^ 0 }

@ number → i { : ~ f 1.5 ^ 0 }

@ closure → i { : f \ i x → i { ^ x } ^ ( f 1 ) }

@ parentheses → i { : i ( x ) 0 ^ 0 }

@ main → i { ^ 0 }
