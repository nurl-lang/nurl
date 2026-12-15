// AGORA-1296: a numeric function called by another; both have their
// equation for every argument (the caller's by the callee's body lemma).

@ inc i n → i {
    ^ + n 1
}

@ twice i n → i {
    : i x ( inc n )
    ^ + x x
}

@ main → i {
    ^ ( twice 2 )
}
