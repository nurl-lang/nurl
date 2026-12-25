// diag_block_closed_early_void.nu — the same in a function that returns
// nothing: what follows its body is met at the top level (AGORA-1380).

@ f i a → v {
    ? > a 1 { ( nurl_println_int a ) } {}
}
( nurl_println_int 2 )
}

@ main → i { ^ 0 }
