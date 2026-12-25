// diag_stray_close.nu — a ')' or ']' too many. It was read as the operand
// that an operator is short of.

@ behind_a_call i x → i {
    ( nurl_println_int + x 1 ) )
    ^ x
}

@ in_a_block i x → i {
    ? > x 1 { ( nurl_println_int x ) ) } {}
    ^ x
}

@ behind_a_binding i x → i {
    : i y ( behind_a_call x ) )
    ^ y
}

@ behind_a_return i x → i { ^ ( in_a_block ( behind_a_call x ) ) ) }

@ a_bracket i x → i { : i y . [i | 1 2] 0] ^ y }

// This one closes its call, and the operator is what is short.
@ short i x → i { ^ ( in_a_block + x ) }

@ main → i { ^ 0 }
