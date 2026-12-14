$ `stdlib/core/string.nu`

// AGORA-1243: a closure that captures an alias of an immutable literal
// binding (`: s b a`) keeps both buffer-backed in the model, as it does the
// literal binding itself (a capture is no view, C.capOKB), and certifies.

@ main → i {
    : s a `literal`
    : s b a
    : ( @ i ) f \ → i { ^ ( nurl_str_len b ) }
    ^ ( f )
}
