$ `stdlib/core/string.nu`

// AGORA-1243: an immutable binding of a literal is the literal's static
// text, a view; a closure that captures it keeps the binding's own buffer
// in the model (a capture is no view, C.capOKB), as before, and certifies.

@ main → i {
    : s a `a literal`
    : ( @ i ) f \ → i { ^ ( nurl_str_len a ) }
    ^ ( f )
}
