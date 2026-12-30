// (AGORA-2139) Memory known by a number, as a library keeps its buffers: who it was is not written in
// the function that frees it, and the author of the `unsafe` code answers for it.
// SAFETY: `at` is what `kept` gave, once.
unsafe @ let_go i at → v { ( nurl_free # s at ) }

// SAFETY: the number is the block's address, for `let_go`.
unsafe @ kept → i { ^ # i ( nurl_malloc 8 ) }

@ main → i {
    ( let_go ( kept ) )
    ^ 0
}
