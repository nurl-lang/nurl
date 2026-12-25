// diag_call_of_a_literal.nu — parentheses are a call, never a group
// (AGORA-1380).

@ f i x → i { ^ ( 5 ) }

@ g → i { ( `x` ) ^ ( f ( 5 ) ) }

@ main → i { ^ 0 }
