// diag_block_closed_early.nu — one `}` too many ends the function, and the
// rest of its body stands outside: the error is at that `}` (AGORA-1380).

@ f i a → i {
    ? > a 1 { ^ 1 } {}
}
^ a
}

@ main → i { ^ 0 }
