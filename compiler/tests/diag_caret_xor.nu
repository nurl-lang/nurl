// diag_caret_xor.nu — `^ a b` looks like an exclusive or, and `^` is the
// return: it returns `a`, and `b` never runs. The exclusive or is `^^`, two
// adjacent carets. It was a warning, and the program returned the first
// operand (AGORA-1380).

@ in_a_binding → i {
    : i a 5
    : i b 3
    : i x ^ a b
    ^ x
}

@ as_a_statement i a i b → i {
    ^ a b
}

@ with_a_literal i a → i {
    ^ a 42
}

// One expression, `+ a b`, and the exclusive or itself.
@ fine i a i b → i {
    ^ + a ^^ a b
}

@ main → i { ^ ( fine 5 3 ) }
