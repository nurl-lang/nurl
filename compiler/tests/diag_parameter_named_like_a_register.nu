// diag_parameter_named_like_a_register.nu — 'r' and a number are the names
// of the compiler's own values (AGORA-1380).

@ f i r1 → i { ^ r1 }

@ g → i {
    : ( @ i i ) h \ i r2 → i { ^ r2 }
    ^ ( h 1 )
}

@ main → i { ^ 0 }
