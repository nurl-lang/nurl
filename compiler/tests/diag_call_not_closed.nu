// diag_call_not_closed.nu — a `( … )` or `[ … ]` still open where the next
// line's statement starts: the error is at the bracket (AGORA-1380).

@ call i a → i {
    : i b ( nurl_abs a
    ^ b
}

@ literal → i {
    : [i xs [i | 1 2 3
    : i y 0
    ^ y
}

@ main → i { ^ 0 }
